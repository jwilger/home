"""Reject unexpected upstream metadata before altering a package pin."""
import json
import pathlib
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
OLD = 'a' * 64
NEW = 'b' * 64
NEW_SRI = 'sha256-u7u7u7u7u7u7u7u7u7u7u7u7u7u7u7u7u7u7u7u7u7s='


def stanza(version, sha256=NEW, package='chatgpt', arch='amd64', filename=None):
    filename = filename or f'pool/main/{package[0]}/{package}/{package}_{version}_{arch}.deb'
    return (f'Package: {package}\nVersion: {version}\nArchitecture: {arch}\n'
            f'Depends: libc6 (>= 2.28),\n libfoo: bar\nFilename: {filename}\nSHA256: {sha256}\n')


class PinUpdaterTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = pathlib.Path(self.tmp.name)
        self.module = self.root / 'package.nix'
        self.original = '{\n    version = "3.6556.2";\n      hash = "sha256-old";\n}\n'
        self.module.write_text(self.original)

    def run_script(self, script, *args):
        return subprocess.run([sys.executable, str(ROOT / 'scripts' / script), *args,
                               '--module', str(self.module)], text=True, capture_output=True)

    def apt(self, index, app='chatgpt'):
        path = self.root / 'Packages'
        path.write_text(index)
        return self.run_script('update-apt-pin', app, '--index', str(path))

    def assert_rejected(self, result):
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.module.read_text(), self.original)

    def test_apt_selects_highest_version_numerically_and_is_then_a_noop(self):
        # Upstream lists releases in publication order and 18.x sorts after 6.x.
        index = '\n'.join([stanza('6.28899.6', OLD), stanza('18.19841.1'), stanza('4.29.0', OLD),
                           stanza('99.0.0', OLD, arch='arm64'),
                           stanza('99.0.0', OLD, package='other')])
        result = self.apt(index)
        self.assertEqual(result.returncode, 0, result.stderr)
        updated = self.module.read_text()
        self.assertEqual(updated, self.original.replace('3.6556.2', '18.19841.1')
                         .replace('sha256-old', NEW_SRI))
        self.assertEqual(self.apt(index).returncode, 0)
        self.assertEqual(self.module.read_text(), updated)

    def test_apt_never_downgrades(self):
        self.assert_rejected(self.apt(stanza('3.6556.1')))

    def test_apt_rejects_unexpected_metadata(self):
        for index in ['', stanza('18.0.0', sha256='xyz'), stanza('18.0.0-beta'),
                      stanza('18.0.0', filename='latest/chatgpt_amd64.deb'),
                      stanza('18.0.0', package='claude-desktop')]:
            with self.subTest(index=index):
                self.assert_rejected(self.apt(index))

    def claude(self, version, manifest):
        path = self.root / 'manifest.json'
        path.write_text(json.dumps(manifest))
        return self.run_script('update-claude-code', '--version', version, '--manifest', str(path))

    def test_claude_code_updates_from_matching_manifest(self):
        manifest = {'version': '3.7000.0',
                    'platforms': {'linux-x64': {'binary': 'claude', 'checksum': NEW},
                                  'darwin-arm64': {'binary': 'claude', 'checksum': OLD}}}
        result = self.claude('3.7000.0', manifest)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.module.read_text(), self.original.replace('3.6556.2', '3.7000.0')
                         .replace('sha256-old', NEW_SRI))

    def test_claude_code_rejects_mismatched_or_incomplete_manifest(self):
        platform = {'linux-x64': {'binary': 'claude', 'checksum': NEW}}
        for version, manifest in [
            ('3.7000.0', {'version': '3.7000.1', 'platforms': platform}),
            ('3.7000.0', {'version': '3.7000.0', 'platforms': {}}),
            ('3.7000.0', {'version': '3.7000.0',
                          'platforms': {'linux-x64': {'binary': 'claude', 'checksum': 'bad'}}}),
            ('3.0.0', {'version': '3.0.0', 'platforms': platform}),
            ('latest', {'version': 'latest', 'platforms': platform}),
        ]:
            with self.subTest(version=version, manifest=manifest):
                self.assert_rejected(self.claude(version, manifest))

    def test_ambiguous_module_is_left_unchanged(self):
        self.original += '{\n  version = "1.0.0";\n}\n'
        self.module.write_text(self.original)
        self.assert_rejected(self.apt(stanza('18.19841.1')))


if __name__ == '__main__':
    unittest.main()
