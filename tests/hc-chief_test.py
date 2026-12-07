#!/usr/bin/env python3
"""Tests for home/bin/hc-chief (SPEC: docs/specs/hc-chief-resume.md).

Run: python3 tests/hc-chief_test.py
Target script: $HC_CHIEF_BIN (default: <repo>/home/bin/hc-chief).

A fake template whose command is `printf '[%s]\\n' TMPL-ARG` is used, so the
script's stdout is the argv it would pass to the agent. No real claude runs.
"""

import json
import os
import re
import shutil
import stat
import subprocess
import tempfile
import unittest

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BIN = os.environ.get("HC_CHIEF_BIN") or os.path.join(REPO, "home", "bin", "hc-chief")
PROGRAMS_JSON = os.path.join(REPO, "home", ".config", "herdr-app", "programs.json")

DEFAULT_RESUME_PROMPT = (
    "セッションを再開しました。~/.config/herdr-core/roles/chief.md を読み直し、"
    "「作業記録と再開」の手順で状態を確かめて人間に報告し、指示を待ってください。"
)
BODY = "テスト用の本文です。BODY-MARKER"
TMPL_ARG = "TMPL-ARG"
UUID_RE = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")
OLD_ID = "11111111-2222-3333-4444-555555555555"

TEMPLATE = (
    "---\n"
    "name: chief\n"
    "description: fake chief for tests\n"
    "command: printf '[%s]\\n' " + TMPL_ARG + "\n"
    "---\n" + BODY + "\n"
)


def cksum_name(path):
    """Record file name: `printf %s "$dir" | cksum` -> <crc>-<length>."""
    out = subprocess.run(
        ["cksum"], input=path.encode("utf-8"), capture_output=True, check=True
    ).stdout.decode()
    crc, length = out.split()[:2]
    return "%s-%s" % (crc, length)


def parse_argv(stdout):
    s = stdout.rstrip("\n")
    if not s:
        return []
    if not (s.startswith("[") and s.endswith("]")):
        raise AssertionError("unexpected fake command output: %r" % stdout)
    return s[1:-1].split("]\n[")


class HcChiefBase(unittest.TestCase):
    def setUp(self):
        self.tmp = os.path.realpath(tempfile.mkdtemp(prefix="hc-chief-test-"))
        self.addCleanup(self._cleanup)
        self.home = self._mkdir("home")
        self.state = self._mkdir("state")
        self.claude = self._mkdir("claude")
        self.work = self._mkdir("work")
        self.template = os.path.join(self.tmp, "chief.md")
        with open(self.template, "w", encoding="utf-8") as f:
            f.write(TEMPLATE)
        self.env = dict(os.environ)
        for k in ("HC_CHIEF_RESUME_PROMPT", "HC_CHIEF_TEMPLATE"):
            self.env.pop(k, None)
        self.env.update(
            HOME=self.home,
            XDG_STATE_HOME=self.state,
            CLAUDE_CONFIG_DIR=self.claude,
            HC_CHIEF_TEMPLATE=self.template,
        )

    def _cleanup(self):
        for root, dirs, _ in os.walk(self.tmp):
            for d in dirs:
                try:
                    os.chmod(os.path.join(root, d), 0o755)
                except OSError:
                    pass
        shutil.rmtree(self.tmp, ignore_errors=True)

    def _mkdir(self, *parts):
        p = os.path.join(self.tmp, *parts)
        os.makedirs(p, exist_ok=True)
        return p

    @property
    def sessions(self):
        return os.path.join(self.state, "hc-chief", "sessions")

    def record_path(self, d):
        return os.path.join(self.sessions, cksum_name(d))

    def write_record(self, d, sid, line2=None):
        os.makedirs(self.sessions, exist_ok=True)
        with open(self.record_path(d), "w", encoding="utf-8") as f:
            f.write("%s\n%s\n" % (sid, d if line2 is None else line2))

    def read_record(self, d):
        with open(self.record_path(d), encoding="utf-8") as f:
            return f.read().splitlines()

    def add_jsonl(self, sid, project="-some-project"):
        p = self._mkdir("claude", "projects", project)
        with open(os.path.join(p, sid + ".jsonl"), "w") as f:
            f.write("{}\n")

    def run_chief(self, *args, cwd=None, env_extra=None, pwd=None):
        cwd = cwd or self.work
        env = dict(self.env)
        env["PWD"] = pwd or cwd
        if env_extra:
            env.update(env_extra)
        r = subprocess.run(
            [BIN] + list(args),
            cwd=cwd,
            env=env,
            capture_output=True,
            timeout=30,
        )
        r.out = r.stdout.decode("utf-8", "replace")
        r.err = r.stderr.decode("utf-8", "replace")
        return r

    # -- assertions --------------------------------------------------------

    def assertNewStart(self, r, extra=()):
        """Returns the new session id."""
        self.assertEqual(r.returncode, 0, r.err)
        argv = parse_argv(r.out)
        self.assertNotIn("--resume", argv)
        self.assertIn("--session-id", argv, argv)
        i = argv.index("--session-id")
        sid = argv[i + 1]
        self.assertRegex(sid, UUID_RE)
        self.assertEqual(argv, [TMPL_ARG] + list(extra) + ["--session-id", sid, "--", BODY])
        return sid

    def assertResume(self, r, sid, extra=(), prompt=DEFAULT_RESUME_PROMPT):
        self.assertEqual(r.returncode, 0, r.err)
        argv = parse_argv(r.out)
        self.assertNotIn("--session-id", argv)
        expected = [TMPL_ARG] + list(extra) + ["--resume", sid]
        if prompt is not None:
            expected += ["--", prompt]
        self.assertEqual(argv, expected)


class AC01NoRecord(HcChiefBase):
    def test_ac1_no_record_starts_new_and_writes_record(self):
        r = self.run_chief()
        sid = self.assertNewStart(r)
        self.assertEqual(self.read_record(self.work), [sid, self.work])

    def test_ac1_no_temp_files_left_in_state_dir(self):
        r = self.run_chief()
        self.assertNewStart(r)
        self.assertEqual(os.listdir(self.sessions), [cksum_name(self.work)])

    def test_ac1_each_new_start_gets_fresh_id(self):
        a = self.assertNewStart(self.run_chief("--new"))
        b = self.assertNewStart(self.run_chief("--new"))
        self.assertNotEqual(a, b)


class AC02Resume(HcChiefBase):
    def test_ac2_record_and_jsonl_resumes(self):
        self.write_record(self.work, OLD_ID)
        self.add_jsonl(OLD_ID, "-any-project-dir")
        r = self.run_chief()
        self.assertResume(r, OLD_ID)
        self.assertEqual(self.read_record(self.work), [OLD_ID, self.work])

    def test_ac2_new_then_resume_roundtrip(self):
        sid = self.assertNewStart(self.run_chief())
        self.add_jsonl(sid)
        self.assertResume(self.run_chief(), sid)


class AC03NoJsonl(HcChiefBase):
    def test_ac3_record_without_jsonl_starts_new_and_replaces_record(self):
        self.write_record(self.work, OLD_ID)
        r = self.run_chief()
        sid = self.assertNewStart(r)
        self.assertNotEqual(sid, OLD_ID)
        self.assertEqual(self.read_record(self.work), [sid, self.work])

    def test_ac3_jsonl_for_other_id_does_not_count(self):
        self.write_record(self.work, OLD_ID)
        self.add_jsonl("99999999-2222-3333-4444-555555555555")
        sid = self.assertNewStart(self.run_chief())
        self.assertEqual(self.read_record(self.work), [sid, self.work])

    def test_ac3_jsonl_two_levels_deep_does_not_count(self):
        self.write_record(self.work, OLD_ID)
        self.add_jsonl(OLD_ID, os.path.join("a", "b"))
        self.assertNewStart(self.run_chief())

    def test_ac3_empty_id_line_is_not_usable(self):
        self.write_record(self.work, "")
        self.add_jsonl("")  # creates projects/-some-project/.jsonl
        sid = self.assertNewStart(self.run_chief())
        self.assertEqual(self.read_record(self.work), [sid, self.work])


class AC04OtherDirectory(HcChiefBase):
    def test_ac4_record_for_other_directory_starts_new(self):
        self.write_record(self.work, OLD_ID, line2="/somewhere/else")
        self.add_jsonl(OLD_ID)
        sid = self.assertNewStart(self.run_chief())
        self.assertNotEqual(sid, OLD_ID)
        self.assertEqual(self.read_record(self.work), [sid, self.work])


class AC05NewFlag(HcChiefBase):
    def test_ac5_new_flag_ignores_usable_record(self):
        self.write_record(self.work, OLD_ID)
        self.add_jsonl(OLD_ID)
        r = self.run_chief("--new")
        self.assertNotIn("--new", parse_argv(r.out))
        sid = self.assertNewStart(r)
        self.assertNotEqual(sid, OLD_ID)
        self.assertEqual(self.read_record(self.work), [sid, self.work])

    def test_ac5_new_not_first_is_passed_through(self):
        self.write_record(self.work, OLD_ID)
        self.add_jsonl(OLD_ID)
        r = self.run_chief("--model", "x", "--new")
        self.assertResume(r, OLD_ID, extra=["--model", "x", "--new"])


class AC06ExtraArgs(HcChiefBase):
    def test_ac6_extra_args_before_resume(self):
        self.write_record(self.work, OLD_ID)
        self.add_jsonl(OLD_ID)
        r = self.run_chief("--model", "x")
        self.assertResume(r, OLD_ID, extra=["--model", "x"])

    def test_ac6_extra_args_before_session_id_without_record(self):
        r = self.run_chief("--model", "x")
        self.assertNewStart(r, extra=["--model", "x"])

    def test_ac6_new_then_extra_args_before_session_id(self):
        self.write_record(self.work, OLD_ID)
        self.add_jsonl(OLD_ID)
        r = self.run_chief("--new", "--model", "x")
        self.assertNewStart(r, extra=["--model", "x"])

    def test_ac6_extra_arg_with_space_is_one_argument(self):
        r = self.run_chief("--append-system-prompt", "a b")
        self.assertNewStart(r, extra=["--append-system-prompt", "a b"])


class AC07ResumePrompt(HcChiefBase):
    def setUp(self):
        super().setUp()
        self.write_record(self.work, OLD_ID)
        self.add_jsonl(OLD_ID)

    def test_ac7_custom_resume_prompt(self):
        r = self.run_chief(env_extra={"HC_CHIEF_RESUME_PROMPT": "custom"})
        self.assertResume(r, OLD_ID, prompt="custom")

    def test_ac7_empty_resume_prompt_omits_separator(self):
        r = self.run_chief(env_extra={"HC_CHIEF_RESUME_PROMPT": ""})
        self.assertResume(r, OLD_ID, prompt=None)
        self.assertNotIn("--", parse_argv(r.out))


class AC08Directories(HcChiefBase):
    def test_ac8_different_directories_keep_separate_records(self):
        a = self._mkdir("dir-a")
        b = self._mkdir("dir-b")
        sa = self.assertNewStart(self.run_chief(cwd=a))
        sb = self.assertNewStart(self.run_chief(cwd=b))
        self.assertNotEqual(sa, sb)
        self.assertEqual(self.read_record(a), [sa, a])
        self.assertEqual(self.read_record(b), [sb, b])
        self.add_jsonl(sa)
        self.add_jsonl(sb)
        self.assertResume(self.run_chief(cwd=a), sa)
        self.assertResume(self.run_chief(cwd=b), sb)

    def test_ac8_symlink_shares_record_with_target(self):
        target = self._mkdir("real-dir")
        link = os.path.join(self.tmp, "link-dir")
        os.symlink(target, link)
        sid = self.assertNewStart(self.run_chief(cwd=link, pwd=link))
        self.assertEqual(self.read_record(target), [sid, target])
        self.assertFalse(os.path.exists(self.record_path(link)))
        self.add_jsonl(sid)
        self.assertResume(self.run_chief(cwd=target), sid)
        self.assertResume(self.run_chief(cwd=link, pwd=link), sid)
        self.assertEqual(os.listdir(self.sessions), [cksum_name(target)])


class AC09TemplateErrors(HcChiefBase):
    def assertTemplateError(self, r):
        self.assertEqual(r.returncode, 1, (r.out, r.err))
        self.assertNotEqual(r.err.strip(), "")
        self.assertNotIn("[" + TMPL_ARG + "]", r.out)

    def test_ac9_unreadable_template_exits_1(self):
        missing = os.path.join(self.tmp, "no-such-template.md")
        r = self.run_chief(env_extra={"HC_CHIEF_TEMPLATE": missing})
        self.assertTemplateError(r)

    def test_ac9_unreadable_template_with_usable_record_exits_1(self):
        self.write_record(self.work, OLD_ID)
        self.add_jsonl(OLD_ID)
        missing = os.path.join(self.tmp, "no-such-template.md")
        r = self.run_chief(env_extra={"HC_CHIEF_TEMPLATE": missing})
        self.assertTemplateError(r)

    def test_ac9_template_without_command_exits_1(self):
        bad = os.path.join(self.tmp, "bad.md")
        with open(bad, "w", encoding="utf-8") as f:
            f.write("---\nname: chief\n---\n" + BODY + "\n")
        r = self.run_chief(env_extra={"HC_CHIEF_TEMPLATE": bad})
        self.assertTemplateError(r)

    def test_ac9_template_without_command_with_new_exits_1(self):
        bad = os.path.join(self.tmp, "bad.md")
        with open(bad, "w", encoding="utf-8") as f:
            f.write("---\nname: chief\n---\n" + BODY + "\n")
        r = self.run_chief("--new", env_extra={"HC_CHIEF_TEMPLATE": bad})
        self.assertTemplateError(r)


class AC10StateNotWritable(HcChiefBase):
    def assertFallback(self, r):
        self.assertEqual(r.returncode, 0, r.err)
        self.assertRegex(r.err, r"(^|\n)hc-chief:")
        self.assertEqual(parse_argv(r.out), [TMPL_ARG, "--", BODY])

    def test_ac10_state_home_is_a_file(self):
        blocker = os.path.join(self.tmp, "state-file")
        with open(blocker, "w") as f:
            f.write("x")
        r = self.run_chief(env_extra={"XDG_STATE_HOME": blocker})
        self.assertFallback(r)

    @unittest.skipIf(hasattr(os, "geteuid") and os.geteuid() == 0, "root ignores modes")
    def test_ac10_sessions_dir_read_only(self):
        os.makedirs(self.sessions)
        os.chmod(self.sessions, stat.S_IRUSR | stat.S_IXUSR)
        r = self.run_chief()
        self.assertFallback(r)

    @unittest.skipIf(hasattr(os, "geteuid") and os.geteuid() == 0, "root ignores modes")
    def test_ac10_read_only_with_extra_args(self):
        os.makedirs(self.sessions)
        os.chmod(self.sessions, stat.S_IRUSR | stat.S_IXUSR)
        r = self.run_chief("--model", "x")
        self.assertEqual(r.returncode, 0, r.err)
        self.assertRegex(r.err, r"(^|\n)hc-chief:")
        self.assertEqual(parse_argv(r.out), [TMPL_ARG, "--model", "x", "--", BODY])


class AC11ProgramsJson(unittest.TestCase):
    def test_ac11_programs_json_has_chief_and_chief_new(self):
        with open(PROGRAMS_JSON, encoding="utf-8") as f:
            data = json.load(f)
        programs = data["programs"]
        self.assertEqual(
            programs["chief"],
            {"name": "Chief", "icon": "icons/claude.svg", "tint": False, "run": ["hc-chief"]},
        )
        self.assertEqual(
            programs["chief-new"],
            {
                "name": "Chief (new)",
                "icon": "icons/claude.svg",
                "tint": False,
                "run": ["hc-chief", "--new"],
            },
        )
        keys = list(programs)
        self.assertEqual(keys.index("chief-new"), keys.index("chief") + 1)


if __name__ == "__main__":
    unittest.main(verbosity=2)
