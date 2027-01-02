#!/usr/bin/env python3
"""Static and shell-argv regression checks; never starts a real AI CLI.

Run: python3 -B tests/worker_templates_test.py
Runtime permissions and billing must be checked separately in Herdr.
"""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
TEMPLATES = ROOT / "home/.config/herdr-core/templates"
NEW_NAMES = (
    "copilot-readonly", "copilot-write",
    "antigravity-readonly", "antigravity-write",
)
SCRATCH = Path(os.environ.get(
    "HC_WORKER_TEST_TMPDIR", Path.home() / ".hermes/cache/scratch",
))


def template(name):
    path = TEMPLATES / (name + ".md")
    if not path.is_file():
        raise AssertionError("missing Worker template: " + name)
    text = path.read_text(encoding="utf-8")
    start, frontmatter, body = text.split("---", 2)
    if start.strip():
        raise AssertionError("frontmatter must be first")
    fields = dict(line.split(": ", 1) for line in frontmatter.strip().splitlines())
    if fields["name"] != name:
        raise AssertionError("name must match filename")
    return fields, body


def option(argv, name):
    if name not in argv:
        raise AssertionError("missing required CLI option: " + name)
    return argv[argv.index(name) + 1]


class WorkerTemplates(unittest.TestCase):
    def argv(self, name):
        # Interpose only the CLI executable, preserving the real template shell
        # expansion. The fake prints arguments, not inherited environment values.
        SCRATCH.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=SCRATCH) as tmp:
            work = Path(tmp) / "work space"
            bindir = Path(tmp) / "bin"
            work.mkdir()
            bindir.mkdir()
            for cli in ("claude", "copilot", "agy"):
                fake = bindir / cli
                fake.write_text(
                    "#!" + sys.executable + "\n"
                    "import json,sys\nprint(json.dumps(sys.argv[1:]))\n",
                    encoding="utf-8",
                )
                fake.chmod(0o700)
            fields, _ = template(name)
            env = {
                "PATH": str(bindir) + os.pathsep + os.defpath,
                "HOME": tmp,
                "TMPDIR": tmp,
            }
            result = subprocess.run(
                ["/bin/sh", "-c", fields["command"]],
                cwd=work, env=env, input="", text=True,
                capture_output=True, timeout=10,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            return json.loads(result.stdout), fields["command"], str(work.resolve())

    def test_claude_readonly_exposes_source_reading_but_no_execution(self):
        for name in ("claude-readonly", "reviewer-claude"):
            with self.subTest(name=name):
                argv, _, _ = self.argv(name)
                self.assertEqual(option(argv, "--permission-mode"), "manual")
                self.assertEqual(set(option(argv, "--tools").split(",")),
                                 {"Read", "Glob", "Grep"})
                self.assertIn("--safe-mode", argv)
                self.assertIn("--strict-mcp-config", argv)
                self.assertEqual(json.loads(option(argv, "--mcp-config")),
                                 {"mcpServers": {}})
                deny = argv[argv.index("--disallowedTools") + 1:]
                for tool in ("Bash", "Edit", "Write", "NotebookEdit", "Agent", "mcp__*"):
                    self.assertIn(tool, deny)
                _, body = template(name)
                self.assertIn("元ファイル", body)
                self.assertIn("最終回答", body)
                self.assertNotIn("hc send <", body)

    def test_legacy_chief_explicitly_uses_human_permission_mode(self):
        argv, _, _ = self.argv("chief")
        self.assertEqual(option(argv, "--permission-mode"), "manual")

    def test_claude_writers_no_longer_auto_allow_output_capable_git(self):
        rules = {"Bash(git diff:*)", "Bash(git log:*)", "Bash(git show:*)"}
        for name in ("claude-write", "researcher-claude", "tester-claude"):
            with self.subTest(name=name):
                argv, _, _ = self.argv(name)
                allowed = argv[argv.index("--allowedTools") + 1:]
                allowed = allowed[:next((i for i, a in enumerate(allowed)
                                        if a.startswith("--")), len(allowed))]
                self.assertFalse(rules.intersection(allowed))
                settings = json.loads(option(argv, "--settings"))
                self.assertTrue(rules <= set(settings["permissions"]["ask"]))

    def test_four_new_templates_have_reporting_and_no_fixed_roles(self):
        for name in NEW_NAMES:
            with self.subTest(name=name):
                fields, body = template(name)
                self.assertIn("完了:", body)
                self.assertIn("中断:", body)
                self.assertIn("元ファイル", body)
                self.assertNotIn("roles/", fields["command"] + body)
                self.assertIn("クレジットの使用・購入を選ばず", body)
                self.assertNotIn("--print", fields["command"])
                self.assertNotIn("--yolo", fields["command"])
                self.assertNotIn("--allow-all", fields["command"])

    def test_copilot_readonly_limits_tools_and_disables_automatic_elevation(self):
        argv, command, _ = self.argv("copilot-readonly")
        self.assertEqual(option(argv, "--mode"), "interactive")
        self.assertEqual(set(option(argv, "--available-tools").split(",")),
                         {"view", "grep", "glob"})
        for rule in ("write", "shell", "memory"):
            self.assertIn(rule, argv)
        self.assertIn("--disable-builtin-mcps", argv)
        self.assertIn("--disallow-temp-dir", argv)
        self.assertIn("COPILOT_ALLOW_ALL=false", command)
        self.assertIn("COPILOT_AUTO_UPDATE=false", command)
        self.assertIn("COPILOT_PLUGIN_DIR_ONLY=true", command)
        self.assertNotIn("--max-ai-credits", argv)
        self.assertNotIn("--model", argv)

    def test_copilot_writer_scopes_edit_allow_to_expanded_cwd(self):
        argv, _, cwd = self.argv("copilot-write")
        tools = set(option(argv, "--available-tools").split(","))
        self.assertTrue({"view", "grep", "glob", "edit", "create", "apply_patch"} <= tools)
        self.assertNotIn("shell", tools)
        self.assertNotIn("--model", argv)
        self.assertEqual(option(argv, "--allow-tool"), "write(" + cwd + "/**)")
        self.assertIn("shell", argv)

    def test_antigravity_readonly_explicitly_denies_all_write_paths(self):
        argv, _, _ = self.argv("antigravity-readonly")
        self.assertEqual(option(argv, "--mode"), "plan")
        settings = json.loads(option(argv, "--settings"))
        deny = set(settings["permissions"]["deny"])
        self.assertTrue({"write_file(*)", "command(*)", "mcp(*)",
                         "read_url(*)", "execute_url(*)"} <= deny)
        self.assertFalse(settings["useG1Credits"])
        self.assertEqual(settings["modelProvider"], "")
        self.assertFalse(settings["allowNonWorkspaceAccess"])
        self.assertEqual(settings["toolPermission"], "request-review")

    def test_antigravity_writer_allows_edits_not_commands_or_paid_credits(self):
        argv, _, _ = self.argv("antigravity-write")
        self.assertEqual(option(argv, "--mode"), "accept-edits")
        settings = json.loads(option(argv, "--settings"))
        deny = set(settings["permissions"]["deny"])
        self.assertIn("command(*)", deny)
        self.assertNotIn("write_file(*)", deny)
        self.assertFalse(settings["useG1Credits"])
        self.assertEqual(settings["modelProvider"], "")
        self.assertFalse(settings["allowNonWorkspaceAccess"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
