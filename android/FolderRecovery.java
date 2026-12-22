package app.darkspace.playlog.preview;

import java.util.Objects;

/** Only known verified byte sequences may replace or restore the published file. */
final class FolderRecovery {
    enum Action { ACCEPT, RESTART, RESTORE, STOP }

    static Action decide(String prior, String next, String current, String backup) {
        if(next==null || next.equals(prior)) return Action.STOP;
        if(backup!=null && !Objects.equals(prior,backup)) return Action.STOP;
        if(next.equals(current)) return Action.ACCEPT;
        if(current!=null) return current.equals(prior)?Action.RESTART:Action.STOP;
        if(prior==null) return Action.RESTART;
        return prior.equals(backup)?Action.RESTORE:Action.STOP;
    }
}
