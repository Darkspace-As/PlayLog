# iOS V4-10–13 candidate retry request

2026-12-23 · Owner requested continued iOS candidate remediation after run 51361105096 showed two native UI interaction timeouts. Product fix merge: `946aba64e97b5732787293364fdd3f7916f9fbea` (PR #15). Local shared-source regression passed; native revalidation still required.

Run all nine required lanes on this main commit, including the full unit, all 16 UI tests and three visual evidence groups. Generate the unsigned arm64 IPA only after every same-SHA lane passes; preserve provenance, SDK, SHA-256 and signature checks. No Android/Web/Desktop builds and no formal Release. Real-account and physical-device acceptance remain pending.
