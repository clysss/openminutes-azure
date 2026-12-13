import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "configure-github-action.sh"
SUBSCRIPTION = "11111111-1111-1111-1111-111111111111"
TENANT = "22222222-2222-2222-2222-222222222222"
CLIENT = "33333333-3333-3333-3333-333333333333"
GROUP_ID = f"/subscriptions/{SUBSCRIPTION}/resourceGroups/example"
SUBSCRIPTION_SCOPE = f"/subscriptions/{SUBSCRIPTION}"


class ConfigureGitHubActionTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        (self.root / "state.json").write_text(json.dumps({
            "app": True, "sp": True, "credentials": [], "roles": [],
        }))
        self.command("gh", """#!/usr/bin/env python3
import json, os, sys
args = sys.argv[1:]
with open(os.environ["CALL_LOG"], "a") as log:
    log.write("gh " + " ".join(args) + "\\n")
if os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN"):
    sys.exit("Token environment variables must not override gh credentials")
if args[:2] == ["auth", "status"]:
    pass
elif args[:1] == ["api"]:
    print("42\\t1000")
elif args[:2] == ["secret", "list"]:
    print(os.environ.get("ENV_SECRETS", "[]"))
elif args[:2] == ["variable", "list"]:
    print(os.environ.get("ENV_VARIABLES", "[]"))
elif args[:2] in (["secret", "set"], ["variable", "set"]):
    if args[0] == "secret":
        sys.stdin.read()
else:
    sys.exit("Unexpected gh command: " + repr(args))
""")
        self.command("az", """#!/usr/bin/env python3
import json, os, pathlib, sys
args = sys.argv[1:]
state_file = pathlib.Path(os.environ["STATE_FILE"])
state = json.loads(state_file.read_text())
with open(os.environ["CALL_LOG"], "a") as log:
    log.write("az " + " ".join(args[:4]) + "\\n")
def output(value):
    print(value if isinstance(value, str) else json.dumps(value))
def value(flag):
    return args[args.index(flag) + 1]
if args[:2] == ["account", "show"]:
    if "--query" in args:
        output(os.environ["SUBSCRIPTION"] if value("--query") == "id" else os.environ["TENANT"])
elif args[:2] == ["account", "set"]:
    pass
elif args[:2] == ["group", "show"]:
    output(os.environ["GROUP_ID"])
elif args[:2] == ["vm", "show"]:
    output(os.environ["GROUP_ID"] + "/providers/Microsoft.Compute/virtualMachines/openminutes-vm")
elif args[:3] == ["ad", "app", "list"]:
    output([{"displayName": "openminutes-azure-github-actions", "appId": os.environ["CLIENT"]}] if state["app"] else [])
elif args[:3] == ["ad", "app", "create"]:
    state["app"] = True
    output(os.environ["CLIENT"])
elif args[:3] == ["ad", "app", "show"]:
    if os.environ.get("FAIL_APP_SHOW"):
        sys.exit("Application is not accessible")
    output("app-object")
elif args[:3] == ["ad", "sp", "list"]:
    output([{"id": "sp-object"}] if state["sp"] else [])
elif args[:3] == ["ad", "sp", "create"]:
    state["sp"] = True
    output("sp-object")
elif args[:4] == ["ad", "app", "federated-credential", "list"]:
    output(state["credentials"])
elif args[:4] == ["ad", "app", "federated-credential", "create"]:
    if os.environ.get("FAIL_FEDERATION"):
        sys.exit("Cannot create federated credential")
    state["credentials"].append(json.loads(value("--parameters")))
elif args[:3] == ["role", "assignment", "list"]:
    if "--all" in args and "--scope" in args:
        sys.exit("group or scope are not required when --all is used")
    output(state["roles"])
elif args[:3] == ["role", "assignment", "create"]:
    if os.environ.get("FAIL_ROLE") in ("1", value("--role")):
        sys.exit("Cannot assign role")
    state["roles"].append({"roleDefinitionName": value("--role"), "scope": value("--scope")})
else:
    sys.exit("Unexpected az command: " + repr(args))
state_file.write_text(json.dumps(state))
""")
        self.env = {
            **os.environ,
            "PATH": f"{self.bin}:{os.environ['PATH']}",
            "CODESPACES": "true",
            "GH_TOKEN": "test-token",
            "GITHUB_TOKEN": "test-token",
            "CALL_LOG": str(self.root / "calls"),
            "STATE_FILE": str(self.root / "state.json"),
            "SUBSCRIPTION": SUBSCRIPTION,
            "TENANT": TENANT,
            "CLIENT": CLIENT,
            "GROUP_ID": GROUP_ID,
        }
        for name in ("AZURE_RESOURCE_GROUP", "AZURE_VM_NAME", "AZURE_SUBSCRIPTION_ID",
                     "AZURE_TENANT_ID", "AZURE_CLIENT_ID"):
            self.env.pop(name, None)

    def command(self, name, content):
        path = self.bin / name
        path.write_text(content)
        path.chmod(0o755)

    def configure(self, *args, **env):
        return subprocess.run(
            ["bash", str(SCRIPT), "-R", "owner/repo", "--resource-group", "example",
             "--subscription-id", SUBSCRIPTION, "--tenant-id", TENANT, *args],
            env={**self.env, **env}, text=True, capture_output=True,
        )

    def calls(self):
        return (self.root / "calls").read_text()

    def test_creates_and_verifies_oidc_and_role_then_sets_github_values(self):
        result = self.configure()
        self.assertEqual(result.returncode, 0, result.stderr)
        state = json.loads((self.root / "state.json").read_text())
        self.assertEqual(
            state["roles"],
            [{"roleDefinitionName": "Contributor", "scope": GROUP_ID},
             {"roleDefinitionName": "Reader", "scope": SUBSCRIPTION_SCOPE}],
        )
        self.assertEqual(
            {item["subject"] for item in state["credentials"]},
            {"repo:owner/repo:environment:production",
             "repo:owner@42/repo@1000:environment:production"},
        )
        self.assertEqual(self.calls().count("gh secret set"), 3)
        self.assertEqual(self.calls().count("gh variable set"), 2)
        self.assertLess(self.calls().index("az role assignment list"), self.calls().index("gh secret set"))
        again = self.configure()
        self.assertEqual(again.returncode, 0, again.stderr)
        self.assertEqual(self.calls().count("az role assignment create"), 2)
        self.assertEqual(self.calls().count("az ad app federated-credential create"), 2)

    def test_dry_run_does_not_create_application_or_write_settings(self):
        (self.root / "state.json").write_text(json.dumps({
            "app": False, "sp": False, "credentials": [], "roles": [],
        }))
        result = self.configure("--dry-run")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Would create Microsoft Entra application", result.stdout)
        self.assertNotIn("create", self.calls())
        self.assertNotIn("gh secret set", self.calls())
        self.assertNotIn("gh variable set", self.calls())

    def test_new_app_and_service_principal_are_configured(self):
        (self.root / "state.json").write_text(json.dumps({
            "app": False, "sp": False, "credentials": [], "roles": [],
        }))
        result = self.configure()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("az ad app create", self.calls())
        self.assertIn("az ad sp create", self.calls())

    def test_role_failure_stops_before_writing_github_values(self):
        result = self.configure(FAIL_ROLE="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Cannot assign role", result.stderr)
        self.assertNotIn("gh secret set", self.calls())
        self.assertNotIn("gh variable set", self.calls())

    def test_subscription_reader_failure_stops_before_writing_github_values(self):
        result = self.configure(FAIL_ROLE="Reader")
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("gh secret set", self.calls())
        self.assertEqual(
            json.loads((self.root / "state.json").read_text())["roles"],
            [{"roleDefinitionName": "Contributor", "scope": GROUP_ID}],
        )

    def test_conflicting_federated_credential_is_not_silently_accepted(self):
        (self.root / "state.json").write_text(json.dumps({
            "app": True, "sp": True, "roles": [],
            "credentials": [{"name": "github-openminutes-production",
                             "subject": "wrong", "issuer": "wrong", "audiences": []}],
        }))
        result = self.configure()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("exists with different settings", result.stderr)
        self.assertNotIn("az role assignment create", self.calls())
        self.assertNotIn("gh secret set", self.calls())

    def test_inaccessible_explicit_application_does_not_create_another(self):
        result = self.configure("--client-id", CLIENT, FAIL_APP_SHOW="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Cannot access the application", result.stderr)
        self.assertNotIn("az ad app create", self.calls())

    def test_environment_overrides_are_rejected_before_cloud_changes(self):
        result = self.configure(ENV_SECRETS='[{"name":"AZURE_CLIENT_ID"}]')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("override repository values", result.stderr)
        self.assertNotIn("az ad app create", self.calls())
        self.assertNotIn("az ad app federated-credential create", self.calls())

    def test_wrong_tenant_is_rejected(self):
        result = self.configure(TENANT="44444444-4444-4444-4444-444444444444")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("different tenant", result.stderr)
        self.assertNotIn("az ad app", self.calls())


if __name__ == "__main__":
    unittest.main()
