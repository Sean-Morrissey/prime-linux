"""Build only anonymous, disposable Git trees. Never publish or commit fixtures."""
from pathlib import Path
import runpy
import subprocess
import tempfile
import unittest

audit = runpy.run_path(str(Path(__file__).resolve().parents[1] /
                            'tools/check-distribution.py'))['audit']


class Distribution(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.repo = Path(directory.name)
        self.git('init', '--quiet', '--template=')

    def git(self, *args):
        return subprocess.check_output(['git', '-C', self.repo, *args], text=True).strip()

    def scan(self, name, body='test\n'):
        p = self.repo / name
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(body)
        self.git('add', '--', name)
        return audit(self.repo, self.git('write-tree'))

    def test_ordinary(self):
        self.assertFalse(self.scan('layer/bin/prime-demo'))

    def test_agent(self):
        self.assertIn('protected paths', self.scan('os/cachyos/payload/skel/.hermes/config.yaml'))

    def test_assets(self):
        self.assertIn('protected paths', self.scan('assets/optimus/logo.png'))

    def test_key(self):
        self.assertIn('protected paths', self.scan('keys/local.key'))

    def test_personal_id(self):
        self.assertIn('sensitive content', self.scan('x', '0' * 12 + '@lid'))

    def test_unexpected_seed(self):
        self.assertIn('unexpected seed files', self.scan('os/cachyos/payload/skel/.config/private'))

    def test_dependency(self):
        self.assertIn('private runtime dependencies', self.scan('layer/bin/prime-x', '~/.hermes/run'))

    def test_hosted_model(self):
        self.assertIn('external service defaults', self.scan('layer/addons/ai/x', 'https://api.openai.com/v1'))

    def test_package(self):
        self.assertIn('excluded package selections', self.scan('layer/addons/x/addon.conf', 'PACKAGES="obsidian other"'))

    def test_unreadable(self):
        with self.assertRaises(subprocess.CalledProcessError):
            audit(self.repo, 'not-a-revision')

    def test_checks_named_tree(self):
        self.scan('user.key')
        old = self.git('write-tree')
        self.git('rm', '--cached', '--quiet', 'user.key')
        self.assertFalse(self.scan('layer/bin/prime-x'))
        self.assertIn('protected paths', audit(self.repo, old))


if __name__ == '__main__':
    unittest.main()
