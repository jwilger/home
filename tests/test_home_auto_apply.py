"""Auto-apply must never touch local work or activate an unbuilt configuration."""
import os
import pathlib
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
GIT_ENV = {'GIT_AUTHOR_NAME': 't', 'GIT_AUTHOR_EMAIL': 't@example.invalid',
           'GIT_COMMITTER_NAME': 't', 'GIT_COMMITTER_EMAIL': 't@example.invalid',
           'GIT_CONFIG_GLOBAL': '/dev/null', 'GIT_CONFIG_SYSTEM': '/dev/null'}


class AutoApplyTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = pathlib.Path(self.tmp.name)
        self.env = {**os.environ, **GIT_ENV, 'HOME': str(self.root)}
        self.remote = self.root / 'remote.git'
        self.upstream = self.root / 'upstream'
        self.checkout = self.root / 'checkout'
        self.git(self.root, 'init', '-q', '--bare', '-b', 'main', str(self.remote))
        self.git(self.root, 'clone', '-q', str(self.remote), str(self.upstream))
        self.commit(self.upstream, 'one')
        self.git(self.upstream, 'push', '-q', 'origin', 'HEAD:main')
        self.git(self.root, 'clone', '-q', str(self.remote), str(self.checkout))
        # A stand-in for nix: records the request and returns a fake generation.
        self.generation = self.root / 'generation'
        self.generation.mkdir()
        self.activated = self.root / 'activated'
        activate = self.generation / 'activate'
        activate.write_text(f'#!/bin/sh\ntouch "{self.activated}"\n')
        activate.chmod(0o755)
        self.requests = self.root / 'requests'
        self.bin = self.root / 'bin'
        self.bin.mkdir()
        self.fake_nix(0)

    def fake_nix(self, status):
        nix = self.bin / 'nix'
        nix.write_text(f'#!/bin/sh\necho "$@" >> "{self.requests}"\n'
                       f'[ {status} -eq 0 ] && echo "{self.generation}"\nexit {status}\n')
        nix.chmod(0o755)

    def git(self, cwd, *args):
        return subprocess.run(['git', *args], cwd=cwd, env=self.env, text=True,
                              capture_output=True, check=True).stdout.strip()

    def commit(self, repo, name):
        (repo / name).write_text(name)
        self.git(repo, 'add', name)
        self.git(repo, 'commit', '-q', '-m', name)
        return self.git(repo, 'rev-parse', 'HEAD')

    def publish(self, name='two'):
        revision = self.commit(self.upstream, name)
        self.git(self.upstream, 'push', '-q', 'origin', 'HEAD:main')
        return revision

    def apply(self):
        env = {**self.env, 'PATH': f'{self.bin}:{self.env["PATH"]}',
               'HOME_AUTO_APPLY_CHECKOUT': str(self.checkout),
               'HOME_AUTO_APPLY_REMOTE': str(self.remote),
               'HOME_AUTO_APPLY_CONFIGURATION': 'user@host',
               'HOME_AUTO_APPLY_CURRENT': str(self.root / 'current')}
        return subprocess.run(['bash', str(ROOT / 'scripts/home-auto-apply')], env=env,
                              text=True, capture_output=True)

    def assert_untouched(self, result, head, reason):
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(reason, result.stdout)
        self.assertEqual(self.git(self.checkout, 'rev-parse', 'HEAD'), head)
        self.assertFalse(self.requests.exists(), 'nothing may be built')
        self.assertFalse(self.activated.exists())

    def test_builds_then_activates_then_fast_forwards(self):
        revision = self.publish()
        result = self.apply()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(f'rev={revision}#homeConfigurations."user@host".activationPackage',
                      self.requests.read_text())
        self.assertTrue(self.activated.exists())
        self.assertEqual(self.git(self.checkout, 'rev-parse', 'HEAD'), revision)

    def test_active_generation_is_not_activated_again(self):
        (self.root / 'current').symlink_to(self.generation)
        result = self.apply()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('already active', result.stdout)
        self.assertFalse(self.activated.exists())

    def test_unapplied_checkout_at_remote_head_is_activated(self):
        result = self.apply()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(self.activated.exists())

    def test_failed_build_changes_nothing_and_fails(self):
        head = self.git(self.checkout, 'rev-parse', 'HEAD')
        self.publish()
        self.fake_nix(1)
        result = self.apply()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('this machine is unchanged', result.stderr)
        self.assertFalse(self.activated.exists())
        self.assertEqual(self.git(self.checkout, 'rev-parse', 'HEAD'), head)

    def test_dirty_checkout_is_skipped(self):
        head = self.git(self.checkout, 'rev-parse', 'HEAD')
        self.publish()
        for name, content in [('one', 'edited'), ('untracked', 'new')]:
            with self.subTest(name=name):
                path = self.checkout / name
                original = path.read_text() if path.exists() else None
                path.write_text(content)
                self.assert_untouched(self.apply(), head, 'uncommitted or untracked')
                self.assertEqual(path.read_text(), content)
                path.unlink() if original is None else path.write_text(original)

    def test_diverged_or_unpushed_checkout_is_skipped(self):
        head = self.commit(self.checkout, 'local')
        self.assert_untouched(self.apply(), head, 'not on origin/main yet')
        self.publish()
        self.assert_untouched(self.apply(), head, 'diverged')

    def test_other_branch_is_skipped(self):
        self.git(self.checkout, 'switch', '-q', '-c', 'topic')
        head = self.git(self.checkout, 'rev-parse', 'HEAD')
        self.publish()
        self.assert_untouched(self.apply(), head, 'not on main')


if __name__ == '__main__':
    unittest.main()
