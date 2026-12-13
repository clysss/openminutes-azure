import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import textwrap
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "update-openminutes.sh"


class UpdateOpenMinutesTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        (self.root / ".env").write_text(
            "OPENMINUTES_SECRET=example\nOPENMINUTES_TAG=0.1\n"
        )
        (self.root / "compose.yaml").write_text("unchanged compose\n")
        (self.root / "compose.override.yaml").write_text("unchanged override\n")
        self.command("docker", """#!/usr/bin/env python3
import json, os, pathlib, sys
args = sys.argv[1:]
with open(os.environ["DOCKER_LOG"], "a") as log:
    log.write(" ".join(args) + "\\n")
if args == ["compose", "config", "--format", "json"]:
    print(json.dumps({"services": {"web": {"environment": {
        "OPENMINUTES_PUBLIC_URL": "https://meetings.example.com"
    }}}}))
elif "ps" in args:
    print(os.environ.get("RUNNING_SERVICES", "web"))
elif "exec" in args:
    if os.environ.get("FAIL_DUMP"):
        sys.exit(1)
    print("database backup")
elif "run" in args:
    volume = args[args.index("-v") + 1]
    pathlib.Path(volume.removesuffix(":/backup"), "data.tgz").write_text("audio backup")
elif "up" in args:
    pathlib.Path(os.environ["UP_FILE"]).touch()
""")
        self.command("systemctl", "#!/bin/sh\nexit 0\n")
        self.command("sleep", "#!/bin/sh\nexit 0\n")
        self.command("curl", """#!/bin/sh
case "$*" in
  *https://*)
    [ -z "${PROXY_DOWN:-}" ] || exit 1
    [ -z "${PROXY_DOWN_AFTER_UP:-}" ] || [ ! -f "$UP_FILE" ] || exit 1
    ;;
esac
printf '{"version":"%s"}\\n' "${RETURN_VERSION:-0.5.2}"
""")
        self.env = os.environ.copy()
        self.env.update({
            "PATH": f"{self.bin}:{self.env['PATH']}",
            "DOCKER_LOG": str(self.root / "docker.log"),
            "UP_FILE": str(self.root / "up"),
        })

    def command(self, name, content):
        path = self.bin / name
        path.write_text(content)
        path.chmod(0o755)

    def run_update(self, **env):
        return subprocess.run(
            ["bash", str(SCRIPT), "0.5.2"],
            cwd=self.root,
            env={**self.env, **env},
            text=True,
            capture_output=True,
        )

    def test_backup_then_update_preserves_proxy_and_running_whisper(self):
        result = self.run_update(RUNNING_SERVICES="web\nwhisper")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("OPENMINUTES_UPDATE_COMPLETED", result.stdout)
        self.assertEqual((self.root / "compose.yaml").read_text(), "unchanged compose\n")
        self.assertEqual((self.root / "compose.override.yaml").read_text(), "unchanged override\n")
        self.assertEqual(
            (self.root / ".env").read_text(),
            "OPENMINUTES_SECRET=example\nOPENMINUTES_TAG=0.5.2\n",
        )
        backups = list((self.root / "backups").iterdir())
        self.assertEqual(len(backups), 1)
        self.assertIn("OPENMINUTES_TAG=0.1", (backups[0] / ".env").read_text())
        self.assertEqual((backups[0] / ".env").stat().st_mode & 0o777, 0o600)
        self.assertTrue((backups[0] / "database.dump").is_file())
        self.assertTrue((backups[0] / "data.tgz").is_file())
        commands = (self.root / "docker.log").read_text()
        self.assertIn("compose --profile local pull", commands)
        self.assertIn("compose --profile local up -d --wait --wait-timeout 300", commands)

    def test_failed_backup_does_not_update(self):
        result = self.run_update(FAIL_DUMP="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("OPENMINUTES_TAG=0.1", (self.root / ".env").read_text())
        self.assertNotIn("pull", (self.root / "docker.log").read_text())

    def test_proxy_failure_before_update_stops_without_backups(self):
        result = self.run_update(PROXY_DOWN="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse((self.root / "backups").exists())
        self.assertIn("OPENMINUTES_TAG=0.1", (self.root / ".env").read_text())

    def test_proxy_failure_after_update_is_not_reported_as_success(self):
        result = self.run_update(PROXY_DOWN_AFTER_UP="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("OPENMINUTES_UPDATE_COMPLETED", result.stdout)
        self.assertIn("Caddy HTTPS proxy did not report the requested version", result.stderr)
        self.assertIn("compose pull", (self.root / "docker.log").read_text())
        self.assertNotIn("compose --profile local pull", (self.root / "docker.log").read_text())

    def test_wrong_version_is_not_reported_as_success(self):
        result = self.run_update(RETURN_VERSION="0.4.0")
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("OPENMINUTES_UPDATE_COMPLETED", result.stdout)

    @unittest.skipUnless(shutil.which("jq"), "jq is required by the GitHub workflow")
    def test_workflow_requires_azure_stdout_success_marker(self):
        self.command("az", '#!/bin/sh\nprintf "%s" "$AZURE_RESULT"\n')
        workflow = (SCRIPT.parents[1] / ".github/workflows/update-containers.yml").read_text()
        step = workflow.split("      - name: Back up and update OpenMinutes on the VM\n", 1)[1]
        command = textwrap.dedent(step.split("        run: |\n", 1)[1])
        for message, expected in [
            ("Enable succeeded: \n[stdout]\nOPENMINUTES_UPDATE_COMPLETED\n\n[stderr]\n", 0),
            ("Enable succeeded: \n[stdout]\nfailed\n\n[stderr]\nOPENMINUTES_UPDATE_COMPLETED\n", 1),
        ]:
            result = subprocess.run(
                ["bash", "-c", command],
                cwd=SCRIPT.parents[1],
                env={
                    **self.env,
                    "TAG": "0.5.2",
                    "RESOURCE_GROUP": "example",
                    "VM_NAME": "example",
                    "RUNNER_TEMP": str(self.root),
                    "AZURE_RESULT": json.dumps({"value": [{
                        "code": "ProvisioningState/succeeded",
                        "message": message,
                    }]}),
                },
                text=True,
                capture_output=True,
            )
            self.assertEqual(result.returncode, expected, result.stderr)
            syntax = subprocess.run(
                ["bash", "-n", str(self.root / "openminutes-update-command.sh")],
                text=True,
                capture_output=True,
            )
            self.assertEqual(syntax.returncode, 0, syntax.stderr)


if __name__ == "__main__":
    unittest.main()
