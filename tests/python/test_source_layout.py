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
        actual=sorted(p.relative_to(ROOT/'ios').as_posix() for p in (ROOT/'ios').rglob('*.swift') if not any(part.endswith('.xcodeproj') for part in p.parts))
        self.assertGreater(len(actual),10)
        self.assertEqual(sorted(listed),actual)
        self.assertIn('{path: AccountRead.js, buildPhase: resources}',sources)
        self.assertTrue((ROOT/'ios/AccountRead.js').is_file())
        self.assertIn('deploymentTarget: "17.0"',project)
        self.assertIn('MARKETING_VERSION: "0.4"',project)
        self.assertIn('PRODUCT_BUNDLE_IDENTIFIER: app.darkspace.playlog',project)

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
