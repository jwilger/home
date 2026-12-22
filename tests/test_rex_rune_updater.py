"""Exercise the Rex Rune release selection without network access."""
import pathlib
import runpy
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = pathlib.Path(__file__).resolve().parents[1]
PIN = '    rex-rune.url = "github:shuv1337/rex-rune/v0.9.0";\n'


def release(tag, **flags):
    return {'tag_name': tag, 'draft': False, 'prerelease': False, **flags}


class RexRuneUpdaterTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with patch.object(sys, 'path', [str(ROOT / 'scripts'), *sys.path]):
            cls.update = staticmethod(runpy.run_path(str(ROOT / 'scripts/update-rex-rune'))['update'])

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.flake = pathlib.Path(tmp.name) / 'flake.nix'
        self.original = '{\n  inputs = {\n' + PIN + '    other.url = "github:org/other/v0.9.0";\n  };\n}\n'
        self.flake.write_text(self.original)
        nix = patch('subprocess.run')
        self.nix = nix.start()
        self.addCleanup(nix.stop)

    def test_updates_only_rex_rune_and_relocks_after_writing(self):
        updated = self.original.replace(PIN, PIN.replace('v0.9.0', 'v0.10.0'))

        def check_pin(*args, **kwargs):
            self.assertEqual(self.flake.read_text(), updated)

        self.nix.side_effect = check_pin
        self.update(release('v0.10.0'), self.flake)
        self.nix.assert_called_once_with(['nix', 'flake', 'lock'], cwd=self.flake.parent, check=True)
        self.assertEqual(self.flake.read_text(), updated)

    def test_equal_and_older_releases_leave_pin_unchanged(self):
        for tag in ['v0.9.0', 'v0.8.9']:
            self.update(release(tag), self.flake)
        self.nix.assert_not_called()
        self.assertEqual(self.flake.read_text(), self.original)

    def test_rejects_unpublished_or_malformed_releases(self):
        for candidate in [release('v0.10.0', draft=True), release('v0.10.0', prerelease=True),
                          release('v0.10.0-rc.1'), release(None)]:
            with self.subTest(candidate=candidate), self.assertRaises(ValueError):
                self.update(candidate, self.flake)
        self.nix.assert_not_called()
        self.assertEqual(self.flake.read_text(), self.original)

    def test_rejects_missing_or_ambiguous_pin(self):
        for text in [self.original.replace(PIN, ''), self.original.replace(PIN, PIN * 2)]:
            self.flake.write_text(text)
            with self.assertRaises(ValueError):
                self.update(release('v0.10.0'), self.flake)
            self.assertEqual(self.flake.read_text(), text)
        self.nix.assert_not_called()

    def test_restores_pin_if_lock_fails(self):
        self.nix.side_effect = subprocess.CalledProcessError(1, ['nix', 'flake', 'lock'])
        with self.assertRaises(subprocess.CalledProcessError):
            self.update(release('v0.10.0'), self.flake)
        self.assertEqual(self.flake.read_text(), self.original)


if __name__ == '__main__':
    unittest.main()
