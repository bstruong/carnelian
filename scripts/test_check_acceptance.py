import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

CHECKER = Path(__file__).with_name("check-acceptance.py").resolve()
SCENARIO = "1. **Given** a service **When** it runs **Then** it returns a result\n   - Test: `test_service_runs`\n"
VALID = "## Intent\nAdd a service.\n\n## Acceptance scenarios (Given / When / Then)\n\n" + SCENARIO
DOCS = "## Intent\nUpdate documentation.\n\n## Acceptance scenarios\n\nN/A — docs/chore; no behavior change\n"


class AcceptanceCheckerTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.env = {k: v for k, v in os.environ.items() if not k.startswith(("GIT_", "GITHUB_"))}
        self.env.update(BASE_REF="main", GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1")
        self.git("init", "-q", "-b", "main")
        self.write("test/service_test.rb", "def test_service_runs; end\ndef test_service_stops; end\n")
        self.write("app/existing.rb", "Existing = StubClient.new\n")
        self.commit()
        self.git("checkout", "-q", "-b", "change")

    def git(self, *args):
        subprocess.run(
            ["git", "-c", "user.name=Test", "-c", "user.email=user@example.com",
             "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null", *args],
            cwd=self.root, env=self.env, check=True, capture_output=True,
        )

    def write(self, path, content):
        target = self.root / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(content)

    def commit(self):
        self.git("add", "-A")
        self.git("commit", "-q", "--allow-empty", "-m", "Change")

    def check(self, body=VALID, files=None, code=0, warnings=()):
        for path, content in (files or {}).items():
            self.write(path, content)
        self.commit()
        output = self.root / ".git" / "output"
        output.write_text("")
        result = subprocess.run(
            [sys.executable, "-B", str(CHECKER)], cwd=self.root,
            env={**self.env, "PR_BODY": body, "GITHUB_OUTPUT": str(output)},
            text=True, capture_output=True,
        )
        self.assertEqual(result.returncode, code, result.stdout + result.stderr)
        actual = [line for line in result.stdout.splitlines() if line.startswith("::warning::")]
        self.assertEqual(len(actual), len(warnings), result.stdout)
        for warning in warnings:
            self.assertIn(warning, result.stdout)
            self.assertIn("- [WARN] ", output.read_text())
            self.assertIn(warning, output.read_text())
        return result.stdout

    def test_complete_acceptance_criteria_pass(self):
        self.check(VALID.replace("\n", "\r\n"), {"app/service.rb": "class Service\nend\n"})

    def test_qualified_python_tests_are_distinct(self):
        self.write("tests/test_service.py", "def test_service_runs(): pass\ndef test_service_stops(): pass\n")
        first = SCENARIO.replace("test_service_runs", "tests/test_service.py::test_service_runs")
        second = SCENARIO.replace("test_service_runs", "tests/test_service.py::TestService::test_service_stops")
        self.check(VALID.replace(SCENARIO, first + second))
        self.check(VALID.replace(SCENARIO, first + first), warnings=("reuses a test",))

    def test_missing_acceptance_criteria_warn_without_failing(self):
        self.check("", warnings=("Missing Intent.", "Missing Given/When/Then"))

    def test_unfilled_template_warns(self):
        body = "## Intent\n<!-- Explain why. -->\n\n## Acceptance scenarios\n1. **Given** … **When** … **Then** …\n   - Test: `test_<snake_case>`\n"
        self.check(body, warnings=("Missing Intent.", "needs a complete Given/When/Then"))

    def test_invalid_test_mappings_warn(self):
        cases = [
            (SCENARIO.replace("`test_service_runs`", "manual check"), "no mapped automated test"),
            (SCENARIO.replace("test_service_runs", "test_unknown"), "not found"),
            (SCENARIO + SCENARIO, "reuses a test"),
        ]
        for scenario, warning in cases:
            with self.subTest(warning=warning):
                self.check(VALID.replace(SCENARIO, scenario), warnings=(warning,))

    def test_docs_exception_warns_when_production_changes(self):
        self.check(DOCS, {"docs/readme.md": "Documentation\n"})
        self.check(DOCS, {"app/service.rb": "class Service\nend\n"}, warnings=("Docs/chore exception",))

    def test_silent_production_stubs_fail(self):
        cases = {
            "app/service.rb": "client = StubClient.new\n",
            "lib/service.py": "mode = os.getenv('MODE', 'stub')\n",
            "src/service.js": "const mode = process.env.MODE || 'offline';\n",
            "app/fallback.rb": "if USE_STUBS\n  client = RealClient.new\nelse\n  client = StubClient.new\nend\n",
        }
        output = self.check(files=cases, code=1)
        for path in cases:
            self.assertIn(f"::error::{path}:", output)

    def test_explicit_opt_in_and_test_stubs_pass(self):
        self.check(files={
            "app/service.rb": "case mode\nwhen 'stub'\n  StubClient.new\nelse\n  RealClient.new\nend\n",
            "lib/service.py": "def build():\n    if USE_MOCKS:\n        return FakeClient()\n    return RealClient()\n",
            "test/stub_test.rb": "client = StubClient.new\n",
            "config/environments/test.rb": "client = StubClient.new\n",
        })

    def test_invalid_base_fails(self):
        self.env["BASE_REF"] = "missing-base"
        result = subprocess.run(
            [sys.executable, "-B", str(CHECKER)], cwd=self.root, env=self.env,
            text=True, capture_output=True,
        )
        self.assertNotEqual(result.returncode, 0)


if __name__ == "__main__":
    unittest.main()
