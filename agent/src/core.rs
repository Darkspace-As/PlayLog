//! Deterministic session state machine: only time bracketed by reliable observations.
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};
use uuid::Uuid;

#[derive(Clone, Debug, Eq, PartialEq, Ord, PartialOrd, Serialize, Deserialize)]
pub struct GameKey {
    pub game_id: String,
    pub installation_id: String,
}

#[derive(Clone, Debug, Eq, PartialEq, Ord, PartialOrd)]
pub struct ProcessKey {
    pub pid: u32,
    /// OS process creation identity: Windows FILETIME or Linux start ticks.
    pub created: u64,
}

#[derive(Clone, Debug)]
pub struct ObservedProcess {
    pub key: ProcessKey,
    /// Normalized local executable identity. Never serialized/exported.
    pub executable_key: String,
}

#[derive(Clone, Debug, Default)]
pub struct Snapshot {
    pub processes: Vec<ObservedProcess>,
    pub unresolved_pids: BTreeSet<u32>,
    /// False means the complete enumeration failed, not an empty game list.
    pub complete: bool,
    /// Optional OS foreground window PID; not a measure of player activity.
    pub foreground_pid: Option<u32>,
}

pub type Rules = BTreeMap<String, GameKey>;

#[derive(Clone, Copy, Debug)]
pub struct ClockSample {
    pub wall_ms: i64,
    pub monotonic_ms: u64,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Session {
    pub id: String,
    pub game: GameKey,
    pub device_id: String,
    pub start_ms: i64,
    pub end_ms: i64,
    pub observed_run_ms: u64,
    /// Only intervals with foreground evidence at both sample boundaries.
    /// This is NOT active play time and may be zero even during gameplay.
    pub foreground_observed_ms: u64,
    pub foreground_known_ms: u64,
    pub end_reason: Option<String>,
}

struct Active {
    session: Session,
    processes: BTreeSet<ProcessKey>,
    foreground: Option<bool>,
}

pub struct Engine {
    device_id: String,
    max_gap_ms: u64,
    wall_tolerance_ms: u64,
    previous: Option<ClockSample>,
    active: BTreeMap<GameKey, Active>,
}

impl Engine {
    pub fn new(device_id: String, max_gap_ms: u64) -> Self {
        Self {
            device_id,
            max_gap_ms,
            wall_tolerance_ms: 500,
            previous: None,
            active: BTreeMap::new(),
        }
    }

    fn elapsed(&self, next: ClockSample) -> Option<u64> {
        let p = self.previous?;
        let mono = next.monotonic_ms.checked_sub(p.monotonic_ms)?;
        let wall = u64::try_from(next.wall_ms.checked_sub(p.wall_ms)?).ok()?;
        (mono <= self.max_gap_ms
            && wall <= self.max_gap_ms.saturating_add(self.wall_tolerance_ms)
            && mono.abs_diff(wall) <= self.wall_tolerance_ms)
            .then_some(mono)
    }

    /// Close all open observations at the last confirmed sample, never at exit time.
    pub fn finish(&mut self, reason: &str) -> Vec<Session> {
        self.previous = None;
        std::mem::take(&mut self.active)
            .into_values()
            .map(|mut active| {
                active.session.end_reason = Some(reason.to_owned());
                active.session
            })
            .collect()
    }

    /// Produce a transactional batch of newly observed or closed sessions. A caller
    /// must stop on persistence failure rather than continue from uncommitted state.
    pub fn observe(
        &mut self,
        sample: ClockSample,
        snapshot: &Snapshot,
        rules: &Rules,
    ) -> Vec<Session> {
        let mut updates = Vec::new();
        let elapsed = self.elapsed(sample);
        if self.previous.is_some() && elapsed.is_none() {
            updates.extend(self.finish("clock_or_sleep_gap"));
        }
        self.previous = Some(sample);

        if !snapshot.complete {
            updates.extend(self.finish("scan_unavailable"));
            return updates;
        }

        let mut running: BTreeMap<GameKey, BTreeSet<ProcessKey>> = BTreeMap::new();
        for p in &snapshot.processes {
            if let Some(game) = rules.get(&p.executable_key) {
                running
                    .entry(game.clone())
                    .or_default()
                    .insert(p.key.clone());
            }
        }
        // Preserve an already observed installation while it is continuous.
        // A second installation of the same work is not a second clock. If
        // several appear together without a prior owner, attribution is unknown.
        let mut owners = BTreeMap::new();
        for (game, processes) in &running {
            let continuous = self
                .active
                .get(game)
                .is_some_and(|a| !a.processes.is_disjoint(processes));
            let owner = owners
                .entry(game.game_id.clone())
                .or_insert((Some(game.clone()), continuous));
            if continuous {
                *owner = (Some(game.clone()), true);
            } else if !owner.1 && owner.0.as_ref() != Some(game) {
                owner.0 = None;
            }
        }
        running.retain(|game, _| owners[&game.game_id].0.as_ref() == Some(game));
        let prior = std::mem::take(&mut self.active);
        for (game, mut a) in prior {
            if let Some(next_processes) = running.get(&game) {
                if !a.processes.is_disjoint(next_processes) {
                    let dt = elapsed.unwrap_or(0);
                    let foreground = snapshot
                        .foreground_pid
                        .map(|pid| next_processes.iter().any(|p| p.pid == pid));
                    a.session.end_ms = sample.wall_ms.max(a.session.end_ms);
                    a.session.observed_run_ms = a.session.observed_run_ms.saturating_add(dt);
                    if a.foreground.is_some() && foreground.is_some() {
                        a.session.foreground_known_ms =
                            a.session.foreground_known_ms.saturating_add(dt);
                    }
                    if a.foreground == Some(true) && foreground == Some(true) {
                        a.session.foreground_observed_ms =
                            a.session.foreground_observed_ms.saturating_add(dt);
                    }
                    a.processes = next_processes.clone();
                    a.foreground = foreground;
                    updates.push(a.session.clone());
                    self.active.insert(game.clone(), a);
                    running.remove(&game);
                    continue;
                }
            }
            let reason = if owners.contains_key(&game.game_id) {
                "process_identity_changed"
            } else if !rules.values().any(|key| key == &game) {
                "mapping_disabled"
            } else if a
                .processes
                .iter()
                .any(|p| snapshot.unresolved_pids.contains(&p.pid))
            {
                "process_access_lost"
            } else {
                "process_exited"
            };
            a.session.end_reason = Some(reason.to_owned());
            updates.push(a.session);
        }

        for (game, processes) in running {
            let foreground = snapshot
                .foreground_pid
                .map(|pid| processes.iter().any(|p| p.pid == pid));
            let session = Session {
                id: Uuid::new_v4().to_string(),
                game: game.clone(),
                device_id: self.device_id.clone(),
                start_ms: sample.wall_ms,
                end_ms: sample.wall_ms,
                observed_run_ms: 0,
                foreground_observed_ms: 0,
                foreground_known_ms: 0,
                end_reason: None,
            };
            updates.push(session.clone());
            self.active.insert(
                game,
                Active {
                    session,
                    processes,
                    foreground,
                },
            );
        }
        updates
    }
}
