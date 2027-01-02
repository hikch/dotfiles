# SPEC: hc-chief resumes the previous Chief session

## Purpose

When the Chief is started with `hc-chief` (Herdr App + menu "Chief"), it
continues the previous Chief conversation for the same folder instead of
starting a new one. A separate menu entry starts a new conversation.

## Scope (files)

- `home/bin/hc-chief` (change)
- `home/.config/herdr-app/programs.json` (add one entry)
- `tests/hc-chief_test.py` (new; tests only, not deployed)

`templates/chief.md` and `hc run chief` are unchanged (hc template launches
always start a new conversation).

## Behaviour

### Usage

```
hc-chief [--new] [agent args...]
```

- `--new` is recognised only as the first argument and is removed before the
  remaining arguments are passed to the agent command (as today, they go
  after the template command and before `--`).
- Template, `command:` and body are read exactly as today
  (`HC_CHIEF_TEMPLATE` override, same error messages and exit 1).

### Session record

- Key: the physical current directory, `pwd -P`.
- State dir: `${XDG_STATE_HOME:-$HOME/.local/state}/hc-chief/sessions/`
  (created with `mkdir -p` when writing).
- Record file name: `printf %s "$dir" | cksum` → `<crc>-<length>` (the two
  numbers joined by `-`).
- Record content: line 1 = session ID (lower-case UUID), line 2 = the
  directory. A record whose line 2 differs from the directory is treated as
  absent (cksum collision) and is overwritten on a new start.

### Choosing resume or new

A record is **usable** when it exists, line 2 matches the directory, line 1
is non-empty, and a file named `<id>.jsonl` exists in some subdirectory of
`${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects/` (one level deep:
`projects/*/<id>.jsonl`).

1. Without `--new` and with a usable record → **resume**:
   `exec <command> [agent args...] --resume <id> -- "<resume prompt>"`
2. Otherwise → **new**:
   - Generate an ID: `uuidgen` (lower-cased); else
     `/proc/sys/kernel/random/uuid`.
   - Write the record (atomically: temp file in the state dir, then `mv`),
     then `exec <command> [agent args...] --session-id <id> -- "<body>"`.
   - If no ID can be generated or the record cannot be written, print a
     warning starting with `hc-chief:` to stderr and start new without
     `--session-id` (same as today's launch). Do not exit with an error.
   - If the body is empty, omit `-- "<body>"` (as today); the same applies
     to the resume prompt.

### Resume prompt

Default (Japanese, one line):

```
セッションを再開しました。~/.config/herdr-core/roles/chief.md を読み直し、「作業記録と再開」の手順で状態を確かめて人間に報告し、指示を待ってください。
```

`HC_CHIEF_RESUME_PROMPT`, when set (even to an empty string), replaces it.

### Herdr App menu

`programs.json` gains, after `chief`:

```json
"chief-new": { "name": "Chief (new)", "icon": "icons/claude.svg", "tint": false, "run": ["hc-chief", "--new"] }
```

## Constraints

- POSIX `sh`, `set -eu`, no bashisms; must work on macOS (BSD tools) and
  Linux.
- No network, no changes outside the files in Scope.
- Out of scope: two Chiefs started in the same folder at the same time
  (both would resume the same session).

## Acceptance criteria

Tests use a fake template whose `command:` prints its argv (e.g.
`printf '[%s]\n'`), plus temporary `HOME`, `XDG_STATE_HOME` and
`CLAUDE_CONFIG_DIR`. No real `claude` is run.

1. No record → new: argv contains `--session-id <uuid>` then `--` and the
   body; a record with that ID and the directory is written.
2. Record + matching `projects/<any>/<id>.jsonl` → resume: argv contains
   `--resume <id>`, `--`, the default resume prompt, and no
   `--session-id`.
3. Record but no `.jsonl` → new, and the record is replaced by a new ID.
4. Record whose line 2 is a different directory → new.
5. `--new` with a usable record → new; the record is replaced; `--new` does
   not appear in argv.
6. Extra args (`hc-chief --model x` and `hc-chief --new --model x`) appear
   after the template command and before `--resume`/`--session-id`.
7. `HC_CHIEF_RESUME_PROMPT=custom` → resume prompt is `custom`; set to empty
   → no `--` and no prompt.
8. Different directories keep separate records; a symlinked path and its
   target share one record (`pwd -P`).
9. Unreadable template / no `command:` → same messages and exit 1 as today.
10. State dir not writable → warning on stderr, starts new without
    `--session-id`, exit status of the fake command (0).
11. `programs.json` is valid JSON with both `chief` and `chief-new`
    entries as above.
12. Manual (Chief, after merge): with real Claude Code, start via
    `hc-chief`, exit, start again in the same folder → the previous
    conversation is shown and the resume prompt is processed.
