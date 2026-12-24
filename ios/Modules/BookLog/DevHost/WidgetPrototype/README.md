# BookLog widget host integration proposal (not registered)

This directory is source-only; DevHost/project.yml deliberately does not include it. No entitlement, production App Group, extension bundle ID, background registration, signing or production @main is selected here.

## Controller approval and wiring
1. Confirm the published module contract and ownership of the App Group, entitlement and Widget extension. Use an explicitly approved group ID, not an example or generated guess.
2. Provide the containing BookLogRoot a `ReadingDigestChannel(directory: groupRoot.appendingPathComponent("BookLog/Automation", isDirectory: true))`. Inject `onReadingDigestChange` to request `WidgetCenter.shared.reloadTimelines(ofKind: "booklog.today.digest.v1")` only after successful changes. The local dev app uses its own private sandbox instead.
3. Add this source to the approved extension target; set its `BookLogDigestAppGroup` Info.plist key to that same group ID, link BookLogCore, and register `BookLogTodayWidget` in the extension's sole WidgetBundle/@main. Never expose the book database, Keychain or network adapter to the widget. App group permissions themselves must be reviewed because another authorized process can access the shared file.
4. Verify native compilation and metadata extraction in Xcode 26. Test the small and medium home-screen sizes, Dynamic Type, privacy redaction, disabled/expired/unknown state, device unlock, date and timezone change, multiple module switching, archive recovery, and revoke while a previous timeline is cached. Do not add lock-screen families without separate approval.
5. WidgetKit refresh is not exact: its UI may still display a previously cached timeline until the OS refreshes it. Source timestamps are displayed, a blank expiry entry is scheduled, and the host requests reload on revoke, but instant removal cannot be guaranteed. If that residual privacy risk is not acceptable, leave the widget disabled/not registered. Shared snapshot is not a real-time read of Reeden.

The shortcut in DevReadingShortcuts.swift is separately compiled only by the development app target. Production adoption must use the controller's intent metadata/registration rules and the same explicitly enabled channel; don't add duplicate shortcuts or register the DevHost app entry point. Apple App Intents and WidgetKit execution are not verified in Linux.
