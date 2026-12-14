import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile
import textwrap
import unittest


ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts" / "build-openminutes.sh"
REVISION = "411fcb0d22fcd54a87b554cacfc222c4bcbd8bff"


class BuildOpenMinutesTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        (self.root / ".env").write_text("OPENMINUTES_SECRET=secret\nOPENMINUTES_TAG=0.5.2\n")
        (self.root / "compose.yaml").write_text("original compose\n")
        (self.root / "compose.override.yaml").write_text("original override\n")
        self.archive = self.root / "source.tar.gz"
        self.write_archive("0.5.2")

        self.command("curl", """#!/usr/bin/env python3
import os, pathlib, sys
if any("github.com/" in arg for arg in sys.argv):
    sys.stdout.buffer.write(open(os.environ["SOURCE_ARCHIVE"], "rb").read())
else:
    if os.environ.get("PROXY_DOWN") and any("https://" in arg for arg in sys.argv):
        sys.exit(1)
    version = "0.5.2" if pathlib.Path(os.environ["UP_FILE"]).exists() else os.environ.get("RETURN_VERSION", "0.5.2")
    print('{"version":"%s"}' % version)
""")
        self.command("docker", """#!/usr/bin/env python3
import json, os, pathlib, sys
args = sys.argv[1:]
with open(os.environ["DOCKER_LOG"], "a") as log:
    log.write(" ".join(args) + "\\n")
if "config" in args:
    print(json.dumps({"services": {"web": {"environment": {
        "OPENMINUTES_PUBLIC_URL": "https://meetings.example.com"
    }}}}))
elif args[:1] == ["build"]:
    if os.environ.get("FAIL_BUILD"):
        sys.exit(1)
elif "exec" in args and "pg_dump" in args:
    if os.environ.get("FAIL_DUMP"):
        sys.exit(1)
    print("database backup")
elif "exec" in args and "node" in args:
    if os.environ.get("BOT_DOWN"):
        sys.exit(1)
elif "run" in args:
    volume = args[args.index("-v") + 1]
    pathlib.Path(volume.removesuffix(":/backup"), "data.tgz").write_text("audio backup")
elif "up" in args:
    pathlib.Path(os.environ["UP_FILE"]).touch()
elif "ps" in args and "--services" in args:
    print(os.environ.get("RUNNING_SERVICES", "web\\nworker\\nbot"))
elif "ps" in args:
    print(args[-1])
elif args[:2] == ["image", "inspect"]:
    service = args[-1].split(":")[0].removeprefix("openminutes-local-")
    print("image-" + service)
elif args[:1] == ["inspect"]:
    print("image-" + args[-1])
""")
        self.command("systemctl", "#!/bin/sh\nexit 0\n")
        self.command("sleep", "#!/bin/sh\nexit 0\n")
        self.env = {
            **os.environ,
            "PATH": f"{self.bin}:{os.environ['PATH']}",
            "TMPDIR": str(self.root),
            "SOURCE_ARCHIVE": str(self.archive),
            "DOCKER_LOG": str(self.root / "docker.log"),
            "UP_FILE": str(self.root / "up"),
        }
        self.env.pop("COMPOSE_FILE", None)

    def command(self, name, content):
        path = self.bin / name
        path.write_text(content)
        path.chmod(0o755)

    def write_archive(self, version):
        with tarfile.open(self.archive, "w:gz") as archive:
            data = json.dumps({"version": version}).encode()
            item = tarfile.TarInfo("openminutes/package.json")
            item.size = len(data)
            archive.addfile(item, io.BytesIO(data))

    def run_build(self, revision=REVISION, **env):
        return subprocess.run(
            ["bash", str(SCRIPT), revision], cwd=self.root,
            env={**self.env, **env}, text=True, capture_output=True,
        )

    def test_builds_pinned_images_and_backs_up_before_restart(self):
        result = self.run_build()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("OPENMINUTES_BUILD_DEPLOYED", result.stdout)
        self.assertEqual((self.root / "compose.yaml").read_text(), "original compose\n")
        self.assertEqual((self.root / "compose.override.yaml").read_text(), "original override\n")
        self.assertEqual((self.root / ".env").read_text(), "OPENMINUTES_SECRET=secret\nOPENMINUTES_TAG=0.5.2\n")
        overlay = (self.root / "compose.local-build.yaml").read_text()
        self.assertIn(f"openminutes-local-bot:{REVISION}", overlay)
        self.assertIn("OPENMINUTES_BOT_BROWSER_URL: http://bot:3001", overlay)
        backup = next((self.root / "backups").iterdir())
        self.assertEqual((backup / ".env").stat().st_mode & 0o777, 0o600)
        self.assertTrue((backup / "database.dump").stat().st_size)
        self.assertTrue((backup / "data.tgz").stat().st_size)
        commands = (self.root / "docker.log").read_text()
        self.assertEqual(commands.count("build --target"), 3)
        self.assertLess(commands.index("pg_dump"), commands.index(" up -d"))
        self.assertIn("-f compose.override.yaml", commands)
        self.assertIn("exec -T web node", commands)

    def test_refuses_bad_revision_or_invalid_source_version_before_building(self):
        self.assertNotEqual(self.run_build("main").returncode, 0)
        self.write_archive("invalid")
        result = self.run_build()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("invalid version", result.stderr)
        self.assertNotIn("build --target", (self.root / "docker.log").read_text())

    def test_allows_version_updates_and_rebuilds_running_local_whisper(self):
        result = self.run_build(RETURN_VERSION="0.4.0", RUNNING_SERVICES="web\nworker\nbot\nwhisper")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Current version: 0.4.0; source version: 0.5.2", result.stdout)
        overlay = (self.root / "compose.local-build.yaml").read_text()
        self.assertIn(f"openminutes-local-whisper:{REVISION}", overlay)
        commands = (self.root / "docker.log").read_text()
        self.assertIn("services/whisper", commands)
        self.assertIn("--profile local up -d --no-deps --wait --wait-timeout 300 web worker bot whisper", commands)

    def test_build_or_backup_failure_never_restarts(self):
        for failure in ("FAIL_BUILD", "FAIL_DUMP"):
            result = self.run_build(**{failure: "1"})
            self.assertNotEqual(result.returncode, 0)
            self.assertFalse((self.root / "up").exists())
            self.assertFalse((self.root / "compose.local-build.yaml").exists())

    def test_unreachable_bot_is_not_reported_as_success(self):
        overlay = self.root / "compose.local-build.yaml"
        overlay.write_text("previous deployment\n")
        result = self.run_build(BOT_DOWN="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("OPENMINUTES_BUILD_DEPLOYED", result.stdout)
        self.assertIn("bot browser did not become ready", result.stderr)
        self.assertEqual(overlay.read_text(), "previous deployment\n")
        backup = next((self.root / "backups").iterdir())
        self.assertEqual((backup / "compose.local-build.yaml").read_text(), "previous deployment\n")

    def test_custom_compose_file_or_broken_proxy_stops_early(self):
        (self.root / ".env").write_text("COMPOSE_FILE=elsewhere.yaml\n")
        self.assertNotEqual(self.run_build().returncode, 0)
        self.assertFalse((self.root / "docker.log").exists())
        (self.root / ".env").write_text("OPENMINUTES_SECRET=secret\n")
        self.assertNotEqual(self.run_build(PROXY_DOWN="1").returncode, 0)
        self.assertNotIn("build --target", (self.root / "docker.log").read_text())

    @unittest.skipUnless(shutil.which("jq"), "jq is required by the GitHub workflow")
    def test_workflow_requires_success_marker_in_azure_stdout(self):
        self.command("az", '#!/bin/sh\nprintf "%s" "$AZURE_RESULT"\n')
        workflow = (ROOT / ".github/workflows/build-on-vm.yml").read_text()
        step = workflow.split("      - name: Build, back up and deploy on the VM\n", 1)[1]
        command = textwrap.dedent(step.split("        run: |\n", 1)[1])
        for message, expected in [
            ("Enable succeeded: \n[stdout]\nOPENMINUTES_BUILD_DEPLOYED\n\n[stderr]\n", 0),
            ("Enable succeeded: \n[stdout]\nfailed\n\n[stderr]\nOPENMINUTES_BUILD_DEPLOYED\n", 1),
        ]:
            result = subprocess.run(
                ["bash", "-c", command], cwd=ROOT, text=True, capture_output=True,
                env={
                    **self.env, "REVISION": REVISION, "RESOURCE_GROUP": "example",
                    "VM_NAME": "example", "RUNNER_TEMP": str(self.root),
                    "AZURE_RESULT": json.dumps({"value": [{
                        "code": "ProvisioningState/succeeded", "message": message,
                    }]}),
                },
            )
            self.assertEqual(result.returncode, expected, result.stderr)
            syntax = subprocess.run(
                ["bash", "-n", str(self.root / "openminutes-build-command.sh")],
                text=True, capture_output=True,
            )
            self.assertEqual(syntax.returncode, 0, syntax.stderr)

    def test_manual_workflow_resolves_main_and_rejects_bad_sha(self):
        self.command("gh", '#!/bin/sh\nprintf "%s\\n" "$MAIN_SHA"\n')
        workflow = (ROOT / ".github/workflows/build-on-vm.yml").read_text()
        self.assertIn("workflow_dispatch:", workflow)
        step = workflow.split("      - name: Resolve OpenMinutes main\n", 1)[1]
        command = textwrap.dedent(step.split("        run: |\n", 1)[1].split(
            "\n      - uses: azure/login", 1
        )[0])
        output = self.root / "github-output"
        for value, expected in [(REVISION, 0), ("main", 1)]:
            result = subprocess.run(
                ["bash", "-c", command], cwd=ROOT, text=True, capture_output=True,
                env={**self.env, "MAIN_SHA": value, "GITHUB_OUTPUT": str(output)},
            )
            self.assertEqual(result.returncode, expected, result.stderr)
        self.assertEqual(output.read_text(), f"revision={REVISION}\n")


if __name__ == "__main__":
    unittest.main()
