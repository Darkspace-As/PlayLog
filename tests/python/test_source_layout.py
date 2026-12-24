"""Static project/packaging checks, not Xcode or Compose builds."""
from pathlib import Path
import re
import unittest

ROOT=Path(__file__).resolve().parents[2]

class SourceLayoutTests(unittest.TestCase):
    def test_ios_manifest_covers_swift_source_and_resource(self):
        project=(ROOT/'ios/project.yml').read_text()
        sources=re.search(r'^    sources: \[(.*)\]$',project,re.M).group(1)
        listed=re.findall(r'\b(?:[\w-]+/)*[\w-]+\.swift\b',sources)
        actual=sorted(p.relative_to(ROOT/'ios').as_posix() for p in (ROOT/'ios').rglob('*.swift') if 'Modules' not in p.relative_to(ROOT/'ios').parts[:1] and not any(part.endswith('.xcodeproj') for part in p.parts))
        self.assertGreater(len(actual),10)
        self.assertEqual(sorted(listed),actual)
        self.assertIn('{path: AccountRead.js, buildPhase: resources}',sources)
        self.assertTrue((ROOT/'ios/AccountRead.js').is_file())
        self.assertIn('deploymentTarget: "17.0"',project)
        self.assertIn('MARKETING_VERSION: "0.4"',project)
        self.assertIn('PRODUCT_BUNDLE_IDENTIFIER: app.darkspace.playlog',project)

    def test_local_packages_are_linked_without_dev_hosts(self):
        project=(ROOT/'ios/project.yml').read_text(encoding="utf8")
        host=(ROOT/'ios/AppShell/PlayLogHost.swift').read_text(encoding="utf8")
        base=ROOT/'ios/Modules'
        self.assertEqual({p.name for p in base.iterdir() if p.is_dir()}, {"BookLog","FilmLog"})
        targets=set()
        for name in ('BookLog','FilmLog'):
            module=base/name
            manifest=(module/'Package.swift').read_text(encoding="utf8")
            self.assertIn(f'{name}:\n    path: Modules/{name}',project)
            self.assertIn(f'package: {name}\n        product: {name}UI',project)
            self.assertIn(f'import {name}UI',host)
            self.assertIn(f'{name}Root(',host)
            self.assertIn(f'.library(name: "{name}UI"',manifest)
            for target in (module/'Sources').iterdir():
                if not target.is_dir(): continue
                self.assertNotIn(target.name,targets)
                targets.add(target.name)
                self.assertIn(f'name: "{target.name}"',manifest)
                if target.name in (name+'Core', name+'UI'):
                    files=list(target.rglob('*.swift'))
                    self.assertTrue(files)
                    for path in files:
                        self.assertNotRegex(path.read_text(encoding='utf8'),r'(?m)^\s*@main\b')
        self.assertNotIn('DevHost', project)
        self.assertNotIn('Fixtures', project)
        self.assertNotIn('Modules/', re.search(r'^    sources: \[(.*)\]$',project,re.M).group(1))

    def test_host_passes_foreground_permission_to_each_independent_root(self):
        ios=ROOT/'ios'
        host=(ios/'AppShell/PlayLogHost.swift').read_text(encoding="utf8")
        for case,prefix,source in (
            ('games','game','Accounts/Accounts.swift'),
            ('books','bookLog','Modules/BookLog/Sources/BookLogUI/BookLogRoot.swift'),
            ('film','filmLog','Modules/FilmLog/Sources/FilmLogUI/FilmDesign.swift'),
        ):
            with self.subTest(module=case):
                body=host.split('case .'+case+':',1)[1].split('case .',1)[0]
                key=prefix+'AutomaticRefreshAllowed'
                self.assertIn(f'.environment(\\.{key}, permitted)',body)
                code=(ios/source).read_text(encoding="utf8")
                self.assertRegex(code,rf'var {key}:\s*Bool')
                if case!='games':
                    self.assertIn('public extension EnvironmentValues',code)
        self.assertEqual(host.count('AutomaticRefreshAllowed, permitted)'),3)

    def test_host_binds_protected_exports_and_only_interactive_browser_continuations(self):
        shell = ROOT / 'ios/AppShell'
        host = (shell / 'PlayLogHost.swift').read_text(encoding='utf8')
        self.assertIn(r'.environment(\.gameRelayProtection, HostFileProtection.gameFiles)', host)
        self.assertIn(r'.environment(\.bookLogExchangeProtection, HostFileProtection.bookFiles)', host)
        self.assertEqual(host.count(r'.environment(\.filmLogInteractiveAuthorizationAllowed, interactive)'), 1)
        self.assertNotIn('.onOpenURL', host)
        self.assertNotIn('CFBundleURLTypes', (shell / 'Info.plist').read_text(encoding='utf8'))
        self.assertNotRegex(host, r'access_token|code_verifier|client_secret|SecItem')
        protection = (shell / 'BackupLock.swift').read_text(encoding='utf8')
        self.assertNotRegex(protection, r'UserDefaults|FileManager|URLSession|os_log|print\(')

    def test_book_wake_has_one_handler_and_no_host_credentials(self):
        ios=ROOT/'ios'
        bridge=(ios/'AppShell/BookWakeBridge.swift').read_text(encoding='utf8')
        host=(ios/'AppShell/PlayLogHost.swift').read_text(encoding='utf8')
        app=(ios/'App/PlayLog.swift').read_text(encoding='utf8')
        self.assertIn('@UIApplicationDelegateAdaptor(PlayLogAppDelegate.self)',app)
        self.assertIn('.environment(\\.bookLogBackgroundRefreshSupported, BookWakeBridge.shared.registered)',host)
        self.assertEqual(bridge.count('BGTaskScheduler.shared.register('),1)
        self.assertIn('BookLogBackgroundRefresh.perform(',bridge)
        self.assertIn('BookLogBackgroundRefresh.authorizationDidChange',bridge)
        self.assertIn('refresh.expirationHandler = {',bridge)
        self.assertNotRegex(bridge, r'SecItem|URLSession|access_token|refresh_token|Authorization:')

    def test_compose_local_bind_mounts_exist(self):
        compose=(ROOT/'compose.yaml').read_text()
        mounts=re.findall(r'^\s*- \./([^:]+):/app/([^\s:]+):ro$',compose,re.M)
        self.assertGreater(len(mounts),10)
        for source,destination in mounts:
            with self.subTest(source=source):
                self.assertTrue((ROOT/source).exists())
                self.assertEqual(source,destination)
        mount_names={src for src,_ in mounts}
        for source in ('server.py','web_shell.py','journal_schema.py','archive_history.py','web','backup.py'):
            self.assertIn(source,mount_names)
