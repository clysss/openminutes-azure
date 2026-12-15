import os
from pathlib import Path
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "check-openminutes-startup.sh"


class CheckOpenMinutesStartupTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.command("systemctl", """#!/bin/sh
[ "$3" != "$DOWN_SYSTEM_SERVICE" ]
""")
        self.command("curl", """#!/bin/sh
[ -z "$WEB_DOWN" ]
""")
        self.command("sleep", "#!/bin/sh\nexit 0\n")
        self.command("journalctl", "#!/bin/sh\necho 'service journal'\n")
        self.command("docker", """#!/bin/sh
if [ "$1 $2" = "compose ps" ]; then
  if [ "$3" = "-q" ]; then
    [ "$4" != "$DOWN_CONTAINER" ] && echo "$4"
  else
    echo 'container status'
  fi
elif [ "$1" = "inspect" ]; then
  if [ "$4" = "$UNHEALTHY_ONCE" ] && [ ! -f "$CHECK_ROOT/checked" ]; then
    touch "$CHECK_ROOT/checked"
    echo 'running unhealthy'
  elif [ "$4" = "$UNHEALTHY_CONTAINER" ]; then
    echo 'running unhealthy'
  else
    echo 'running healthy'
  fi
elif [ "$1 $2" = "compose logs" ]; then
  echo 'container logs'
fi
""")

    def command(self, name, content):
        path = self.bin / name
        path.write_text(content)
        path.chmod(0o755)

    def check(self, **env):
        return subprocess.run(
            [
                "bash", "-c",
                'cd() { if [[ "$1" == /opt/openminutes ]]; then '
                'builtin cd "$CHECK_ROOT"; else builtin cd "$@"; fi; }; source "$1"',
                "bash", str(SCRIPT),
            ],
            env={**os.environ, "PATH": f"{self.bin}:{os.environ['PATH']}",
                 "CHECK_ROOT": str(self.root), **env},
            text=True,
            capture_output=True,
        )

    def test_ready_does_not_print_logs(self):
        result = self.check()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), "OPENMINUTES_START_READY")

    def test_unhealthy_or_missing_container_prints_logs_and_fails(self):
        for env in ({"UNHEALTHY_CONTAINER": "db"}, {"DOWN_CONTAINER": "bot"}):
            with self.subTest(env=env):
                result = self.check(**env)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("container logs", result.stdout)
                self.assertIn("service journal", result.stdout)
                self.assertTrue(result.stdout.rstrip().endswith("OPENMINUTES_START_FAILED"))

    def test_waits_until_container_is_healthy(self):
        result = self.check(UNHEALTHY_ONCE="db")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue((self.root / "checked").exists())
        self.assertEqual(result.stdout.strip(), "OPENMINUTES_START_READY")

    def test_web_or_caddy_failure_prints_logs_and_fails(self):
        for env in ({"WEB_DOWN": "1"}, {"DOWN_SYSTEM_SERVICE": "caddy"}):
            with self.subTest(env=env):
                result = self.check(**env)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("container logs", result.stdout)
                self.assertIn("service journal", result.stdout)


if __name__ == "__main__":
    unittest.main()
