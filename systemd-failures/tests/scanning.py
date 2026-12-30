"""Exercise the actual embedded shell commands with isolated service trees."""
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

SOURCE = (Path(__file__).resolve().parents[1] / 'backend.luau').read_text()
def command(name):
    return re.search(r'M\.' + name + r' = \[\[(.*?)\]\]', SOURCE, re.S)[1]

class ScanningTests(unittest.TestCase):
    def test_scanning_and_deduplication(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            system = root / 'system'
            user = root / 'service'
            binary = root / 'bin'
            for path in (system, user, binary):
                path.mkdir()
            for name in ('healthy', 'broken', 'space and $name', 'disabled'):
                (system / name).mkdir()
            (user / 'user-broken').mkdir()
            fake = binary / 'sv'
            fake.write_text('''#!/bin/sh
case "$2" in
  */healthy) printf 'run: %s: (pid 1) 30s\\n' "$2" ;;
  */disabled) printf 'down: %s: 30s, normally up\\n' "$2" ;;
  *) printf 'down: %s: 20s, normally up, want up\\n' "$2" ;;
esac
''')
            fake.chmod(0o755)
            env = dict(os.environ, PATH=str(binary)+':/usr/bin:/bin', HOME=str(root), SVDIR=str(user), XDG_CONFIG_HOME=str(root/'config'))
            script = command('runitCommand').replace('/var/service', str(system))
            result = subprocess.run(['sh', '-c', script], env=env, text=True, capture_output=True, check=True)
            lines = result.stdout.splitlines()
            self.assertEqual(len(lines), 5)
            self.assertEqual(sum(line.startswith('user\t') for line in lines), 1)
            self.assertTrue(any('space and $name' in line for line in lines))
            self.assertEqual(result.stderr, '')

    def test_pid_one_detection_ignores_installed_tools(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            fake = root/'readlink'
            fake.write_text('#!/bin/sh\nprintf "%s\\n" "$TEST_INIT"\n')
            fake.chmod(0o755)
            for executable, expected in (('/usr/lib/systemd/systemd', 'systemd'), ('/usr/bin/runit', 'runit'), ('/sbin/runit-init', 'runit')):
                env = dict(os.environ, PATH=str(root)+':/usr/bin:/bin', TEST_INIT=executable)
                result = subprocess.run(['sh', '-c', command('detectCommand')], env=env, text=True, capture_output=True, check=True)
                self.assertEqual(result.stdout.strip(), expected)

if __name__ == '__main__':
    unittest.main()
