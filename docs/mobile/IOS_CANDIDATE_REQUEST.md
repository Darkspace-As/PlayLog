# iOS V4-10–13 candidate request

2026-12-23 · Owner approved one iOS candidate build after validation. Product source merge: `63053e887add8e01d851ffa1a02d9dbab590e980`. CI trigger configuration merge: `703257c6d0d43faf3aba8629cf5c2507eb483300`.

Run the full seven-lane `PlayLog iOS unified validation` on this main commit. Generate the unsigned arm64 IPA only after every same-SHA lane passes; preserve provenance, SDK, SHA-256 and signature checks. No Android/Web/Desktop builds and no formal Release. Real-account and physical-device acceptance remain pending.
