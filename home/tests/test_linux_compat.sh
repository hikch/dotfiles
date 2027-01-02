#!/bin/sh
# Linux compatibility / existing-bug tests (T010).
#
# Spec: docs/SPEC-dotfiles-linux.md (acceptance A1-A8, A10, A13, A14)
#
# Everything runs in a mktemp sandbox: HOME, DOTFILES_DIR and the working
# directory are replaced, and git / make / curl / wget / devbox / which / grep
# / bash are replaced by fakes placed first on PATH where the behaviour under
# test depends on them. The real $HOME and the repository are never written
# (checked at the end with git status). No network is used: every download
# tool the code under test could reach is a fake.
#
# Real tools used as-is: sh, dash (if present), bash, ssh (-G only, no
# connection), git (A10 only, local). Login shells and fish are NOT run: the
# start-up files evaluate brew shellenv from absolute paths, which would put a
# real devbox before the fakes. A7 evaluates only .profile's devbox shellenv
# line with the fake; A8 checks config.fish for `which` calls.
#
# Not verifiable here (see the report): A3 for Homebrew (the brew paths are
# absolute, /opt/homebrew and /usr/local cannot be faked), A4 without
# /bin/bash, A6 on a Linux OpenSSH, whole logins of A7/A8, A9, A11, A12, and
# `make test` itself (A10).
set -eu

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd -P)
HOME_DIR=$(cd "$SCRIPT_DIR/.." && pwd -P)
ROOT_DIR=$(cd "$HOME_DIR/.." && pwd -P)

# Real tools come from the PATH the test was started with (NixOS has only env
# and sh in /usr/bin and /bin). Fakes are always put before it.
SYS_PATH=$PATH

# path_without <cmd>: SYS_PATH without the directories that hold <cmd>
path_without() {
    _out=
    _ifs=$IFS
    IFS=:
    for _d in $SYS_PATH; do
        [ -n "$_d" ] || continue
        if [ -x "$_d/$1" ] && [ ! -d "$_d/$1" ]; then continue; fi
        _out="${_out:+$_out:}$_d"
    done
    IFS=$_ifs
    printf '%s\n' "$_out"
}
FISH=${FISH:-$(command -v fish 2>/dev/null || true)}
DASH=$(command -v dash 2>/dev/null || true)
ZSH=$(command -v zsh 2>/dev/null || true)
BASH_BIN=$(command -v bash 2>/dev/null || true)

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT INT TERM
WORK=$(cd -P "$WORK" && pwd -P)

PASS=0
FAIL=0
SKIP=0
LOG="$WORK/last.log"

pass() { PASS=$((PASS + 1)); echo "  ok: $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  FAIL: $1"; }
skip() { SKIP=$((SKIP + 1)); echo "  skip: $1"; }
section() { echo ""; echo "--- $1 ---"; }

# show <file>: indent a log file into the test output
show() {
    [ "${SHOW_LINES:-12}" -gt 0 ] || return 0
    [ -s "$1" ] && sed 's/^/    | /' "$1" | head -n "${SHOW_LINES:-12}" || true
}

new_dir() {
    mkdir -p "$WORK/$1"
    (cd "$WORK/$1" && pwd -P)
}

guard_sandbox() {
    case "$1" in
        "$WORK"/*) ;;
        *) echo "refusing to use a path outside the sandbox: $1"; exit 2 ;;
    esac
}

# capture <out> <err> <cmd...>: run, keep stdout/stderr apart, exit code in RC
capture() {
    _o=$1
    _e=$2
    shift 2
    RC=0
    "$@" >"$_o" 2>"$_e" || RC=$?
}

# deploy_home <sandbox> [make args]: home/Makefile deploy into the sandbox, rc in RC
deploy_home() {
    _sb=$1
    shift
    guard_sandbox "$_sb"
    RC=0
    env HOME="$_sb" make -C "$HOME_DIR" deploy "$@" >"$LOG" 2>&1 || RC=$?
}

resolve_dir() { (cd -P "$1" 2>/dev/null && pwd -P) || true; }

mkexe() {
    cat >"$1"
    chmod +x "$1"
}

REPO_STATUS_BEFORE="$WORK/repo-status.before"
git -C "$ROOT_DIR" status --porcelain --untracked-files=all >"$REPO_STATUS_BEFORE" 2>/dev/null || true

echo "Work dir: $WORK"
echo "Repo:     $ROOT_DIR"

# ==========================================================================
# A1 (E1): bootstrap.sh exit codes and messages
# ==========================================================================
section "A1 bootstrap: exit status, failed stage, existing checkout"

# A PATH base of plain utilities, without git / curl / wget / make / devbox
BASE="$WORK/base"
mkdir "$BASE"
for _c in sh dash bash mkdir mv rm cat tar gzip gunzip uname ls pwd env dirname \
    basename sed grep tr head tail cp chmod ln readlink id expr sleep touch find mktemp; do
    _p=$(PATH=$SYS_PATH command -v "$_c" 2>/dev/null || true)
    case "$_p" in /*) ln -s "$_p" "$BASE/$_c" ;; esac
done

# fake_bootstrap_bin <dir> <tools...>: fakes used by bootstrap (logs in $FAKE_LOG_DIR)
fake_bootstrap_bin() {
    _d=$1
    shift
    mkdir -p "$_d"
    mkexe "$_d/xcode-select" <<'EOF'
#!/bin/sh
echo /Library/Developer/CommandLineTools
EOF
    mkexe "$_d/make" <<'EOF'
#!/bin/sh
printf '%s|%s\n' "$(pwd -P)" "$*" >>"$FAKE_LOG_DIR/make.log"
exit "${FAKE_MAKE_RC:-0}"
EOF
    for _t in "$@"; do
        case $_t in
            git) mkexe "$_d/git" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$FAKE_LOG_DIR/git.log"
if [ "${FAKE_GIT_RC:-0}" -ne 0 ]; then
    echo "fatal: unable to access 'https://github.com/...': fake failure" >&2
    exit "$FAKE_GIT_RC"
fi
if [ "${1:-}" = clone ]; then
    for _a in "$@"; do _last=$_a; done
    mkdir -p "$_last"
    echo "fake clone" >"$_last/Makefile"
fi
exit 0
EOF
            ;;
            curl) mkexe "$_d/curl" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$FAKE_LOG_DIR/curl.log"
if [ "${FAKE_CURL_RC:-0}" -ne 0 ]; then
    echo "curl: (22) The requested URL returned error: 404" >&2
    exit "$FAKE_CURL_RC"
fi
cat "$FAKE_TARBALL"
EOF
            ;;
        esac
    done
}

# a local tarball with the layout of GitHub's archive/main.tar.gz
mkdir -p "$WORK/tarsrc/dotfiles-main"
echo "from tarball" >"$WORK/tarsrc/dotfiles-main/Makefile"
(cd "$WORK/tarsrc" && tar czf "$WORK/main.tar.gz" dotfiles-main)
printf 'this is not a gzip archive\n' >"$WORK/garbage.tar.gz"

# bootstrap <case> <fakebin> <DOTFILES_DIR> [VAR=value...]: out/err in $WORK/bs-<case>.*
bootstrap() {
    _case=$1
    _bin=$2
    _dir=$3
    shift 3
    _logd="$WORK/bslog-$_case"
    _sb="$WORK/bshome-$_case"
    _cwd="$WORK/bscwd-$_case"
    guard_sandbox "$_dir"
    # like the default ~/dotfiles, the parent of DOTFILES_DIR exists
    mkdir -p "$_logd" "$_sb" "$_cwd" "$(dirname "$_dir")"
    RC=0
    (cd "$_cwd" && env -i HOME="$_sb" PATH="$_bin:$BASE" DOTFILES_DIR="$_dir" \
        FAKE_LOG_DIR="$_logd" FAKE_TARBALL="$WORK/main.tar.gz" "$@" \
        sh "$ROOT_DIR/bootstrap.sh") >"$WORK/bs-$_case.out" 2>&1 || RC=$?
    BS_OUT="$WORK/bs-$_case.out"
    BS_LOGD=$_logd
}

# make_called_in <logdir> <dir>: fake make ran `deploy` with cwd = dir
make_called_in() {
    [ -f "$1/make.log" ] && grep -q "^$2|.*deploy" "$1/make.log"
}

BIN_GIT="$WORK/bin-git"
fake_bootstrap_bin "$BIN_GIT" git
BIN_CURL="$WORK/bin-curl"
fake_bootstrap_bin "$BIN_CURL" curl

# A1-1: clone and deploy succeed -> 0, deploy run inside DOTFILES_DIR
D="$WORK/t1/dotfiles"
bootstrap ok "$BIN_GIT" "$D"
if [ "$RC" -eq 0 ] && make_called_in "$BS_LOGD" "$D"; then
    pass "A1 git: clone ok + deploy ok -> exit 0, make deploy in DOTFILES_DIR"
else
    fail "A1 git: clone ok + deploy ok -> exit $RC (want 0), make log: $(cat "$BS_LOGD/make.log" 2>/dev/null || echo none)"
    show "$BS_OUT"
fi

# A1-2: clone fails -> non-zero, deploy not attempted
D="$WORK/t2/dotfiles"
bootstrap clonefail "$BIN_GIT" "$D" FAKE_GIT_RC=128
if [ "$RC" -ne 0 ]; then
    pass "A1 git: clone failure -> non-zero exit ($RC)"
else
    fail "A1 git: clone failure -> exit 0 (want non-zero)"
    show "$BS_OUT"
fi
if [ ! -s "$BS_LOGD/make.log" ]; then
    pass "A1 git: clone failure -> deploy is not run"
else
    fail "A1 git: clone failure -> make was still run: $(cat "$BS_LOGD/make.log")"
fi

# A1-3: deploy fails -> non-zero, no misleading "Could not create directory"
D="$WORK/t3/dotfiles"
bootstrap deployfail "$BIN_GIT" "$D" FAKE_MAKE_RC=2
if [ "$RC" -ne 0 ]; then
    pass "A1 git: deploy failure -> non-zero exit ($RC)"
else
    fail "A1 git: deploy failure -> exit 0 (want non-zero)"
    show "$BS_OUT"
fi
if grep -qi "could not create directory" "$BS_OUT"; then
    fail "A1 git: deploy failure reported as 'Could not create directory' (wrong stage)"
elif grep -qi "deploy" "$BS_OUT"; then
    pass "A1 git: deploy failure message names the deploy stage"
else
    fail "A1 git: deploy failure message does not mention deploy"
    show "$BS_OUT"
fi

# A1-4: DOTFILES_DIR exists -> non-zero, untouched, tells the next step
D="$WORK/t4/dotfiles"
mkdir -p "$D"
echo "user data" >"$D/marker"
bootstrap exists "$BIN_GIT" "$D"
if [ "$RC" -ne 0 ]; then
    pass "A1 existing DOTFILES_DIR -> non-zero exit ($RC)"
else
    fail "A1 existing DOTFILES_DIR -> exit 0 (want non-zero)"
fi
if [ "$(cat "$D/marker")" = "user data" ] && [ "$(ls -A "$D")" = "marker" ] \
    && [ ! -s "$BS_LOGD/git.log" ] && [ ! -s "$BS_LOGD/make.log" ]; then
    pass "A1 existing DOTFILES_DIR -> nothing changed, no clone, no deploy"
else
    fail "A1 existing DOTFILES_DIR -> contents changed or git/make ran ($(ls -A "$D" | tr '\n' ' '))"
fi
if grep -q "make deploy" "$BS_OUT"; then
    pass "A1 existing DOTFILES_DIR -> message shows the next step (make deploy)"
else
    fail "A1 existing DOTFILES_DIR -> message does not show 'make deploy'"
    show "$BS_OUT"
fi

# A1-5: DOTFILES_DIR with a space (quoting)
D="$WORK/t5/with space/dotfiles"
bootstrap space "$BIN_GIT" "$D"
if [ "$RC" -eq 0 ] && make_called_in "$BS_LOGD" "$D"; then
    pass "A1 git: DOTFILES_DIR with a space -> exit 0, deploy in that directory"
else
    fail "A1 git: DOTFILES_DIR with a space -> exit $RC, make log: $(cat "$BS_LOGD/make.log" 2>/dev/null || echo none)"
    show "$BS_OUT"
fi

# A1-6: no git, tarball via curl succeeds
D="$WORK/t6/dotfiles"
bootstrap tarok "$BIN_CURL" "$D"
if [ "$RC" -eq 0 ] && [ "$(cat "$D/Makefile" 2>/dev/null)" = "from tarball" ] \
    && make_called_in "$BS_LOGD" "$D"; then
    pass "A1 tarball: download + extract + deploy ok -> exit 0, tree in DOTFILES_DIR"
else
    fail "A1 tarball: exit $RC, DOTFILES_DIR/Makefile='$(cat "$D/Makefile" 2>/dev/null || true)', make log: $(cat "$BS_LOGD/make.log" 2>/dev/null || echo none)"
    show "$BS_OUT"
fi

# A1-7: no git, curl fails
D="$WORK/t7/dotfiles"
bootstrap curlfail "$BIN_CURL" "$D" FAKE_CURL_RC=22
if [ "$RC" -ne 0 ] && [ ! -s "$BS_LOGD/make.log" ]; then
    pass "A1 tarball: download failure -> non-zero exit, no deploy"
else
    fail "A1 tarball: download failure -> exit $RC, make log: $(cat "$BS_LOGD/make.log" 2>/dev/null || echo none)"
    show "$BS_OUT"
fi

# A1-8: no git, broken archive
D="$WORK/t8/dotfiles"
bootstrap tarbad "$BIN_CURL" "$D" FAKE_TARBALL="$WORK/garbage.tar.gz"
if [ "$RC" -ne 0 ] && [ ! -s "$BS_LOGD/make.log" ]; then
    pass "A1 tarball: broken archive -> non-zero exit, no deploy"
else
    fail "A1 tarball: broken archive -> exit $RC, make log: $(cat "$BS_LOGD/make.log" 2>/dev/null || echo none)"
    show "$BS_OUT"
fi

# A1-9: tarball ok, deploy fails
D="$WORK/t9/dotfiles"
bootstrap tardeployfail "$BIN_CURL" "$D" FAKE_MAKE_RC=2
if [ "$RC" -ne 0 ]; then
    pass "A1 tarball: deploy failure -> non-zero exit ($RC)"
else
    fail "A1 tarball: deploy failure -> exit 0 (want non-zero)"
    show "$BS_OUT"
fi

# A1-10: syntax
if sh -n "$ROOT_DIR/bootstrap.sh" 2>"$LOG"; then
    pass "A1 sh -n bootstrap.sh"
else
    fail "A1 sh -n bootstrap.sh"
    show "$LOG"
fi
if [ -n "$DASH" ]; then
    if "$DASH" -n "$ROOT_DIR/bootstrap.sh" 2>"$LOG"; then
        pass "A1 dash -n bootstrap.sh"
    else
        fail "A1 dash -n bootstrap.sh"
        show "$LOG"
    fi
else
    skip "A1 dash -n bootstrap.sh (dash not found)"
fi

# ==========================================================================
# A2 (E2): no GNU grep "stray \" warning; comment/blank lines unchanged
# ==========================================================================
section "A2 CANDIDATES_HOST parsing with a GNU-grep-like grep"

GNUGREP="$WORK/bin-gnugrep"
mkdir "$GNUGREP"
REAL_GREP=$(PATH=$SYS_PATH command -v grep)
mkexe "$GNUGREP/grep" <<EOF
#!/bin/sh
# GNU grep >= 3.8: a backslash before '#' in a pattern is warned about
for _a in "\$@"; do
    case "\$_a" in
        *'\\#'*) echo "grep: warning: stray \\\\ before #" >&2 ;;
    esac
done
exec "$REAL_GREP" "\$@"
EOF

HOSTS="$(new_dir a2-hosts)"
mkdir -p "$HOSTS/grephost/.config/herdr" "$HOSTS/grephost/.config/gh"
echo "host herdr" >"$HOSTS/grephost/.config/herdr/marker"
echo "host gh" >"$HOSTS/grephost/.config/gh/config.yml"
printf '# comment line\n\n.config/herdr\n#.config/gh/config.yml\n\n' >"$HOSTS/grephost/CANDIDATES_HOST"
SB=$(new_dir a2-home)
RC=0
env HOME="$SB" PATH="$GNUGREP:$PATH" make -C "$HOME_DIR" deploy HOST=grephost HOSTS_DIR="$HOSTS" \
    >"$LOG" 2>&1 || RC=$?
if [ "$RC" -ne 0 ]; then
    fail "A2 deploy with host overlay failed (exit $RC)"
    show "$LOG"
else
    if grep -q "stray" "$LOG"; then
        fail "A2 grep warns 'stray \\ before #' during deploy"
        grep "stray" "$LOG" | head -n 3 | sed 's/^/    | /'
    else
        pass "A2 no 'stray \\' warning from grep during deploy"
    fi
    if [ "$(resolve_dir "$SB/.config/herdr")" = "$(resolve_dir "$HOSTS/grephost/.config/herdr")" ]; then
        pass "A2 non-comment line in CANDIDATES_HOST is used (.config/herdr -> host)"
    else
        fail "A2 .config/herdr -> '$(readlink "$SB/.config/herdr" 2>/dev/null || true)', want host overlay"
    fi
    if [ -L "$SB/.config/gh/config.yml" ] && cmp -s "$SB/.config/gh/config.yml" "$HOME_DIR/.config/gh/config.yml"; then
        pass "A2 commented-out line is ignored (.config/gh/config.yml -> home/)"
    else
        fail "A2 .config/gh/config.yml -> '$(readlink "$SB/.config/gh/config.yml" 2>/dev/null || true)', want home/"
    fi
fi
# the same fake grep over every make in the home Makefile that parses CANDIDATES_HOST
RC=0
env HOME="$SB" PATH="$GNUGREP:$PATH" make -C "$HOME_DIR" deploy/dry-run HOST=grephost HOSTS_DIR="$HOSTS" \
    >"$LOG" 2>&1 || RC=$?
if [ "$RC" -eq 0 ] && ! grep -q "stray" "$LOG"; then
    pass "A2 no 'stray \\' warning from grep during deploy/dry-run"
else
    fail "A2 deploy/dry-run exit $RC or grep 'stray' warning"
    grep "stray" "$LOG" | head -n 3 | sed 's/^/    | /' || true
fi

# ==========================================================================
# A3 (E4): devbox-install does nothing when devbox is on PATH
# ==========================================================================
section "A3 devbox-install with fake devbox / curl / wget / bash"

# fake_dl_bin <dir> [devbox]: curl/wget/bash fakes that never touch the network
fake_dl_bin() {
    mkdir -p "$1"
    mkexe "$1/curl" <<'EOF'
#!/bin/sh
printf 'curl %s\n' "$*" >>"$FAKE_LOG_DIR/download.log"
exit 7
EOF
    mkexe "$1/wget" <<'EOF'
#!/bin/sh
printf 'wget %s\n' "$*" >>"$FAKE_LOG_DIR/download.log"
exit 4
EOF
    # as make's shell (bash -c ...) behave like bash; as `| bash` swallow the installer
    mkexe "$1/bash" <<EOF
#!/bin/sh
if [ "\$#" -gt 0 ]; then exec "$BASH_BIN" "\$@"; fi
echo "bash <stdin>" >>"\$FAKE_LOG_DIR/download.log"
cat >/dev/null
exit 0
EOF
    if [ "${2:-}" = devbox ]; then
        mkexe "$1/devbox" <<'EOF'
#!/bin/sh
printf 'devbox %s\n' "$*" >>"$FAKE_LOG_DIR/devbox.log"
case "$*" in version*|--version*) echo "0.16.0" ;; esac
exit 0
EOF
    fi
}

# PATH without devbox: links to the tools that make and its recipes use, taken
# from SYS_PATH (on NixOS devbox shares one bin directory with make, sh, ...,
# so the directory itself cannot be left out)
NODBX="$WORK/bin-nodevbox"
mkdir "$NODBX"
for _c in make sh bash env hostname uname grep egrep awk sed sort tr head tail cat \
    echo printf test true false dirname basename mkdir rm ls pwd id expr which; do
    _p=$(command -v "$_c" 2>/dev/null || true)
    case "$_p" in /*) ln -s "$_p" "$NODBX/$_c" ;; esac
done

for _with in yes no; do
    _bin="$WORK/bin-dbx-$_with"
    _logd=$(new_dir "dbxlog-$_with")
    if [ "$_with" = yes ]; then fake_dl_bin "$_bin" devbox; else fake_dl_bin "$_bin"; fi
    SB=$(new_dir "dbxhome-$_with")
    if [ "$_with" = yes ]; then _rest=$SYS_PATH; else _rest=$NODBX; fi
    RC=0
    env -i HOME="$SB" PATH="$_bin:$_rest" FAKE_LOG_DIR="$_logd" \
        make -C "$ROOT_DIR" devbox-install >"$LOG" 2>&1 || RC=$?
    if [ "$_with" = yes ]; then
        if [ "$RC" -eq 0 ] && [ ! -s "$_logd/download.log" ]; then
            pass "A3 devbox on PATH -> devbox-install exits 0 without running the installer"
        else
            fail "A3 devbox on PATH -> exit $RC, installer activity: $(tr '\n' ';' <"$_logd/download.log" 2>/dev/null || echo none)"
            show "$LOG"
        fi
    else
        if [ -s "$_logd/download.log" ]; then
            pass "A3 devbox not on PATH -> devbox-install still tries the installer"
        else
            fail "A3 devbox not on PATH -> installer was not attempted (exit $RC)"
            show "$LOG"
        fi
    fi
done

# ==========================================================================
# A4 (L1): root make deploy / help keep working (macOS, /bin/bash present)
# ==========================================================================
section "A4 root Makefile: help, deploy/dry-run, deploy"

SB=$(new_dir a4-home)
for _t in help deploy/dry-run deploy; do
    RC=0
    env HOME="$SB" make -C "$ROOT_DIR" "$_t" >"$LOG" 2>&1 || RC=$?
    if [ "$RC" -eq 0 ] && ! grep -q "No such file or directory" "$LOG"; then
        pass "A4 root make $_t"
    else
        fail "A4 root make $_t (exit $RC)"
        show "$LOG"
    fi
done
if [ -L "$SB/.profile" ] || [ -L "$SB/.gitconfig" ]; then
    pass "A4 root make deploy created links in HOME"
else
    fail "A4 root make deploy created no links in HOME"
fi

# ==========================================================================
# A5 (L2): fish skeleton config.fish and empty directories
# ==========================================================================
section "A5 deploy over fish's first-run skeleton"

TEMPLATE="$WORK/fish-template"
printf 'if status is-interactive\n    # Commands to run in interactive sessions can go here\nend\n' >"$TEMPLATE"
# Fixture check without a checksum tool: the same text built another way
# (line by line, 4 leading spaces on line 2), same size as the SPEC (87 bytes).
{
    echo 'if status is-interactive'
    echo '    # Commands to run in interactive sessions can go here'
    echo 'end'
} >"$WORK/fish-template.check"
_size=$(wc -c <"$TEMPLATE" | tr -d ' ')
if cmp -s "$TEMPLATE" "$WORK/fish-template.check" && [ "$_size" = 87 ]; then
    pass "A5 fixture: template is the SPEC's 87-byte skeleton"
else
    fail "A5 fixture: template is $_size bytes or differs from the SPEC text (test bug)"
fi

FISH_REL=.config/fish

# fish_home <name> [dirs...]: sandbox HOME with ~/.config/fish and the given empty dirs
fish_home() {
    _n=$1
    shift
    _h=$(new_dir "a5-$_n")
    mkdir -p "$_h/$FISH_REL"
    for _d in "$@"; do mkdir -p "$_h/$FISH_REL/$_d"; done
    echo "$_h"
}

# template_copies <sandbox>: regular files (symlinks not followed) equal to the template
template_copies() {
    find "$1" -type f -size -2k 2>/dev/null | while IFS= read -r _f; do
        if cmp -s "$_f" "$TEMPLATE"; then echo "$_f"; fi
    done
}

# assert_fish_linked <sandbox> <label>
assert_fish_linked() {
    _h=$1
    if [ -L "$_h/$FISH_REL/config.fish" ] && cmp -s "$_h/$FISH_REL/config.fish" "$HOME_DIR/$FISH_REL/config.fish"; then
        pass "$2: config.fish is linked to home/"
    else
        fail "$2: config.fish is not a link to home/ ($(ls -ld "$_h/$FISH_REL/config.fish" 2>&1))"
    fi
    if [ -d "$_h/$FISH_REL/conf.d" ] && [ -L "$_h/$FISH_REL/conf.d" ] \
        && [ "$(resolve_dir "$_h/$FISH_REL/conf.d")" = "$(resolve_dir "$HOME_DIR/$FISH_REL/conf.d")" ]; then
        pass "$2: conf.d is linked to home/"
    else
        fail "$2: conf.d is not a link to home/ ($(ls -ld "$_h/$FISH_REL/conf.d" 2>&1))"
    fi
    if [ -L "$_h/$FISH_REL/functions/fish_prompt.fish" ]; then
        pass "$2: functions/fish_prompt.fish is linked"
    else
        fail "$2: functions/fish_prompt.fish is not linked"
    fi
}

# (a) exact template + the empty dirs fish creates
SB=$(fish_home exact conf.d functions completions)
cp "$TEMPLATE" "$SB/$FISH_REL/config.fish"
deploy_home "$SB"
if [ "$RC" -eq 0 ]; then
    pass "A5 template config.fish + empty conf.d/functions/completions -> deploy succeeds"
    assert_fish_linked "$SB" "A5 template"
    if [ -n "$(template_copies "$SB")" ]; then
        pass "A5 template: the skeleton is kept as a backup ($(template_copies "$SB" | head -n 1 | sed "s|^$SB|~|"))"
    else
        fail "A5 template: no backup with the template's bytes found in HOME"
    fi
    _bk=$(template_copies "$SB" | wc -l | tr -d ' ')
    deploy_home "$SB"
    if [ "$RC" -eq 0 ] && [ "$(template_copies "$SB" | wc -l | tr -d ' ')" = "$_bk" ]; then
        pass "A5 template: second deploy succeeds and keeps the backup"
    else
        fail "A5 template: second deploy exit $RC or backup changed"
        show "$LOG"
    fi
else
    fail "A5 template config.fish + empty dirs -> deploy failed (exit $RC)"
    show "$LOG"
fi

# (b) template only
SB=$(fish_home onlytemplate)
cp "$TEMPLATE" "$SB/$FISH_REL/config.fish"
deploy_home "$SB"
if [ "$RC" -eq 0 ] && [ -L "$SB/$FISH_REL/config.fish" ] && [ -n "$(template_copies "$SB")" ]; then
    pass "A5 template config.fish alone -> deploy succeeds, backup kept"
else
    fail "A5 template config.fish alone -> exit $RC"
    show "$LOG"
fi

# (c) empty dirs only
SB=$(fish_home onlydirs conf.d functions completions)
deploy_home "$SB"
if [ "$RC" -eq 0 ] && [ -L "$SB/$FISH_REL/conf.d" ]; then
    pass "A5 empty conf.d/functions/completions only -> deploy succeeds, conf.d linked"
else
    fail "A5 empty dirs only -> exit $RC"
    show "$LOG"
fi

# (d) config.fish that differs from the template by one byte -> stop, untouched
_variant=0
for _v in nonl threespaces case extranl extrachar; do
    _variant=$((_variant + 1))
    _f="$WORK/variant-$_v"
    case $_v in
        nonl) printf 'if status is-interactive\n    # Commands to run in interactive sessions can go here\nend' >"$_f" ;;
        threespaces) printf 'if status is-interactive\n   # Commands to run in interactive sessions can go here\nend\n' >"$_f" ;;
        case) printf 'if status is-interactive\n    # commands to run in interactive sessions can go here\nend\n' >"$_f" ;;
        extranl) printf 'if status is-interactive\n    # Commands to run in interactive sessions can go here\nend\n\n' >"$_f" ;;
        extrachar) printf 'if status is-interactive\n    # Commands to run in interactive sessions can go here\nend\n#' >"$_f" ;;
    esac
    SB=$(fish_home "diff-$_v" conf.d functions completions)
    cp "$_f" "$SB/$FISH_REL/config.fish"
    deploy_home "$SB"
    if [ "$RC" -ne 0 ] && [ ! -L "$SB/$FISH_REL/config.fish" ] && cmp -s "$SB/$FISH_REL/config.fish" "$_f"; then
        pass "A5 config.fish one byte off ($_v, $(wc -c <"$_f" | tr -d ' ') bytes) -> deploy stops, file untouched"
    else
        fail "A5 config.fish one byte off ($_v) -> exit $RC, $(ls -ld "$SB/$FISH_REL/config.fish" 2>&1)"
    fi
done

# (e) template + non-empty conf.d -> stop, user file kept
SB=$(fish_home nonempty conf.d functions completions)
cp "$TEMPLATE" "$SB/$FISH_REL/config.fish"
echo "set -g mine 1" >"$SB/$FISH_REL/conf.d/mine.fish"
deploy_home "$SB"
if [ "$RC" -ne 0 ] && [ ! -L "$SB/$FISH_REL/conf.d" ] \
    && [ "$(cat "$SB/$FISH_REL/conf.d/mine.fish" 2>/dev/null)" = "set -g mine 1" ] \
    && [ -n "$(template_copies "$SB")" ]; then
    pass "A5 template + non-empty conf.d -> deploy stops, conf.d/mine.fish and the template kept"
else
    fail "A5 template + non-empty conf.d -> exit $RC, conf.d: $(ls -ld "$SB/$FISH_REL/conf.d" 2>&1)"
fi

# (f) conf.d containing only an empty sub-directory is not empty
SB=$(fish_home nestedempty conf.d/sub)
deploy_home "$SB"
if [ "$RC" -ne 0 ] && [ -d "$SB/$FISH_REL/conf.d/sub" ] && [ ! -L "$SB/$FISH_REL/conf.d" ]; then
    pass "A5 conf.d with an empty sub-directory -> deploy stops, kept"
else
    fail "A5 conf.d with an empty sub-directory -> exit $RC, $(ls -ld "$SB/$FISH_REL/conf.d" 2>&1)"
fi

# (g) conf.d is an empty regular file, not a directory
SB=$(fish_home conffile)
: >"$SB/$FISH_REL/conf.d"
deploy_home "$SB"
if [ "$RC" -ne 0 ] && [ -f "$SB/$FISH_REL/conf.d" ] && [ ! -L "$SB/$FISH_REL/conf.d" ]; then
    pass "A5 conf.d as an empty regular file -> deploy stops, kept"
else
    fail "A5 conf.d as an empty regular file -> exit $RC, $(ls -ld "$SB/$FISH_REL/conf.d" 2>&1)"
fi

# (h) other real files still stop the deploy
SB=$(fish_home otherfish conf.d)
cp "$TEMPLATE" "$SB/$FISH_REL/config.fish"
echo "jorgebucaran/fisher" >"$SB/$FISH_REL/fish_plugins"
deploy_home "$SB"
if [ "$RC" -ne 0 ] && [ -f "$SB/$FISH_REL/fish_plugins" ] && [ ! -L "$SB/$FISH_REL/fish_plugins" ] \
    && [ "$(cat "$SB/$FISH_REL/fish_plugins")" = "jorgebucaran/fisher" ]; then
    pass "A5 template + real fish_plugins -> deploy stops, fish_plugins kept"
else
    fail "A5 template + real fish_plugins -> exit $RC, $(ls -ld "$SB/$FISH_REL/fish_plugins" 2>&1)"
fi
# another PARTIAL_LINKS item outside fish (note: top-level files such as
# ~/.vimrc were never protected, so they are not tested here)
SB=$(new_dir a5-gh)
mkdir -p "$SB/.config/gh"
echo "git_protocol: ssh" >"$SB/.config/gh/config.yml"
deploy_home "$SB"
if [ "$RC" -ne 0 ] && [ ! -L "$SB/.config/gh/config.yml" ] \
    && [ "$(cat "$SB/.config/gh/config.yml")" = "git_protocol: ssh" ]; then
    pass "A5 real ~/.config/gh/config.yml -> deploy stops, kept (existing protection)"
else
    fail "A5 real ~/.config/gh/config.yml -> exit $RC, $(ls -ld "$SB/.config/gh/config.yml" 2>&1)"
fi
SB=$(new_dir a5-emptyfile)
mkdir -p "$SB/$FISH_REL"
: >"$SB/$FISH_REL/config.fish"
deploy_home "$SB"
if [ "$RC" -ne 0 ] && [ -f "$SB/$FISH_REL/config.fish" ] && [ ! -L "$SB/$FISH_REL/config.fish" ]; then
    pass "A5 empty config.fish (0 bytes) -> deploy stops, kept"
else
    fail "A5 empty config.fish -> exit $RC, $(ls -ld "$SB/$FISH_REL/config.fish" 2>&1)"
fi

# ==========================================================================
# A6 (L3): ssh config
# ==========================================================================
section "A6 ssh config"

SSH_CONFIG="$HOME_DIR/.ssh/config"
SB=$(new_dir a6-home)
RC=0
env -i HOME="$SB" PATH="$SYS_PATH" ssh -G -F "$SSH_CONFIG" t010-test.invalid >"$WORK/ssh.out" 2>"$LOG" || RC=$?
if [ "$RC" -eq 0 ]; then
    pass "A6 ssh -G with home/.ssh/config succeeds on this host"
    if [ "$(uname -s)" = Darwin ]; then
        # Apple's ssh -G does not print usekeychain, so check the config itself
        if grep -qi '^usekeychain yes' "$WORK/ssh.out" \
            || grep -qiE '^[[:space:]]*usekeychain[[:space:]=]+yes' "$SSH_CONFIG"; then
            pass "A6 macOS: UseKeychain yes is kept"
        else
            fail "A6 macOS: UseKeychain yes is gone"
        fi
    fi
else
    fail "A6 ssh -G failed (exit $RC)"
    show "$LOG"
fi
# A Linux OpenSSH aborts on UseKeychain unless an earlier IgnoreUnknown lists it.
if awk '
    /^[ \t]*(#|$)/ { next }
    {
        line = $0; sub(/^[ \t]+/, "", line)
        key = line; sub(/[ \t=].*/, "", key); key = tolower(key)
        if (key == "ignoreunknown") { if (tolower(line) ~ /usekeychain/) ig = 1; next }
        if (key == "usekeychain") { seen = 1; if (!ig) bad = 1 }
    }
    END { exit (bad ? 1 : 0) }
' "$SSH_CONFIG"; then
    pass "A6 Linux: every UseKeychain comes after an IgnoreUnknown listing it"
else
    fail "A6 Linux: UseKeychain appears without a preceding 'IgnoreUnknown UseKeychain'"
fi

# ==========================================================================
# A7 (L4) / A8 (L5): .profile's devbox shellenv with a fake devbox; config.fish
# ==========================================================================
section "A7 .profile devbox shellenv with SHELL=fish|zsh; A8 config.fish which"

DBX="$WORK/bin-devbox"
mkdir "$DBX"
MARK="$WORK/devbox-mark/bin"
# Like devbox: `global shellenv` prints fish syntax when $SHELL is fish, POSIX otherwise.
mkexe "$DBX/devbox" <<'EOF'
#!/bin/sh
printf 'SHELL=%s args=%s\n' "${SHELL:-}" "$*" >>"$FAKE_LOG_DIR/devbox.log"
case " $* " in
    *" global "*shellenv*) ;;
    *) exit 0 ;;
esac
case "${SHELL:-}" in
    *fish)
        cat <<EOT
set -gx PATH "$FAKE_DEVBOX_MARK" \$PATH;
if not type refresh-global >/dev/null 2>&1
    function refresh-global
        eval (devbox global shellenv --preserve-path-stack -r | string collect)
    end
end
EOT
        ;;
    *)
        cat <<EOT
export PATH="$FAKE_DEVBOX_MARK:\$PATH";
if ! type refresh-global >/dev/null 2>&1; then
    alias refresh-global='eval "\$(devbox global shellenv --preserve-path-stack -r)" && hash -r'
fi
EOT
        ;;
esac
EOF

FISH_SHELL=${FISH:-/usr/bin/fish}
DBXLOG=$(new_dir dbxlog-profile)
A7_HOME=$(new_dir a7-home)

# Whole login shells are not run here: .profile evaluates brew shellenv from
# absolute paths, which puts a real devbox before the fakes on PATH (network).
# Whole logins are checked on the real hosts by Chief. Here only the devbox
# shellenv line(s) of home/.profile are taken out and evaluated with the fake.
PROFILE_DBX="$WORK/profile-devbox.sh"
grep -E 'devbox[^#]*shellenv' "$HOME_DIR/.profile" | grep -vE '^[[:space:]]*#' \
    | sed 's/^[[:space:]]*//' >"$PROFILE_DBX" || true
if [ ! -s "$PROFILE_DBX" ]; then
    fail "A7 no devbox shellenv line found in home/.profile"
else
    echo "  (from home/.profile: $(tr '\n' ' ' <"$PROFILE_DBX"))"
    for _sh in sh bash dash; do
        case $_sh in
            sh) _bin=sh ;;
            bash) _bin=$BASH_BIN ;;
            dash) _bin=$DASH ;;
        esac
        if [ -z "$_bin" ]; then
            skip "A7 $_sh not found"
            continue
        fi
        for _s in fish zsh; do
            if [ "$_s" = fish ]; then _sv=$FISH_SHELL; else _sv=${ZSH:-/bin/zsh}; fi
            : >"$DBXLOG/devbox.log"
            RC=0
            env -i HOME="$A7_HOME" SHELL="$_sv" PATH="$DBX:$SYS_PATH" FAKE_LOG_DIR="$DBXLOG" \
                FAKE_DEVBOX_MARK="$MARK" \
                "$_bin" -c '. "$1"; printf "%s\n" "$PATH"' a7 "$PROFILE_DBX" \
                >"$WORK/a7.out" 2>"$WORK/a7.err" </dev/null || RC=$?
            if [ ! -s "$DBXLOG/devbox.log" ]; then
                fail "A7 $_sh, SHELL=$_s: the fake devbox was not called (test precondition)"
                show "$WORK/a7.err"
                continue
            fi
            if [ "$RC" -eq 0 ] && ! grep -qiE 'syntax error|unexpected' "$WORK/a7.err"; then
                pass "A7 $_sh, SHELL=$_s: .profile's devbox shellenv evaluates without error"
            else
                fail "A7 $_sh, SHELL=$_s: .profile's devbox shellenv fails (exit $RC)"
                show "$WORK/a7.err"
            fi
            if grep -q "$MARK" "$WORK/a7.out"; then
                pass "A7 $_sh, SHELL=$_s: devbox global PATH applied"
            else
                fail "A7 $_sh, SHELL=$_s: devbox global PATH not applied"
            fi
        done
    done
fi

# A8: fish is not run either (same reason). config.fish must not call `which`
# (GNU which prints "which: no <cmd> in (...)" on every miss).
if awk '
    /^[ \t]*#/ { next }
    { line = $0; sub(/#.*/, "", line) }
    line ~ /(^|[^A-Za-z0-9_.-])which[ \t]/ { print FILENAME ":" FNR ": " $0; hit = 1 }
    END { exit hit ? 1 : 0 }
' "$HOME_DIR/.config/fish/config.fish" >"$LOG"; then
    pass "A8 config.fish does not call which"
else
    fail "A8 config.fish still calls which ($(wc -l <"$LOG" | tr -d ' ') lines)"
    show "$LOG"
fi

# ==========================================================================
# A10 (L7, L8): git reads ~/.gitignore_global; test_deploy.sh runs without /bin/bash
# ==========================================================================
section "A10 git excludesfile and test_deploy.sh interpreter"

SB=$(new_dir a10-home)
cp "$HOME_DIR/.gitconfig" "$SB/.gitconfig"
echo "*.t010-ignored" >"$SB/.gitignore_global"
mkdir -p "$SB/.config" "$SB/repo"
RC=0
env -i HOME="$SB" PATH="$SYS_PATH" XDG_CONFIG_HOME="$SB/.config" GIT_CONFIG_NOSYSTEM=1 \
    git init -q "$SB/repo" >"$LOG" 2>&1 || RC=$?
: >"$SB/repo/a.t010-ignored"
if [ "$RC" -eq 0 ] && env -i HOME="$SB" PATH="$SYS_PATH" XDG_CONFIG_HOME="$SB/.config" GIT_CONFIG_NOSYSTEM=1 \
    git -C "$SB/repo" check-ignore -q a.t010-ignored 2>>"$LOG"; then
    pass "A10 git uses \$HOME/.gitignore_global as core.excludesfile"
else
    _x=$(env -i HOME="$SB" PATH="$SYS_PATH" GIT_CONFIG_NOSYSTEM=1 git config --global --get core.excludesfile 2>/dev/null || true)
    fail "A10 git does not read \$HOME/.gitignore_global (core.excludesfile=$_x)"
fi

# How `make test` starts test_deploy.sh: directly (shebang) or via an interpreter
_line=$(make -n -C "$HOME_DIR" test 2>/dev/null | grep 'test_deploy\.sh' | head -n 1 || true)
_shebang=$(head -n 1 "$HOME_DIR/tests/test_deploy.sh")
case "$_line" in
    ./tests/test_deploy.sh* | tests/test_deploy.sh* | */tests/test_deploy.sh*)
        case "$_shebang" in
            '#!/usr/bin/env '* | '#!/bin/sh' | '#!/bin/sh '*)
                pass "A10 test_deploy.sh shebang works without /bin/bash ($_shebang)" ;;
            *) fail "A10 test_deploy.sh is run directly with shebang '$_shebang' (missing on NixOS)" ;;
        esac
        ;;
    '')
        fail "A10 make -n test does not mention test_deploy.sh" ;;
    /bin/bash*)
        fail "A10 make test runs test_deploy.sh with /bin/bash" ;;
    *)
        pass "A10 make test runs test_deploy.sh through an interpreter ($_line)" ;;
esac

# ==========================================================================
# A13 (E5): make vim works without a terminal and keeps the ~/.vimrc link
# ==========================================================================
section "A13 make vim without a terminal"

VIMBIN="$WORK/bin-vim"
mkdir "$VIMBIN"
# git: `clone ... <dest>` creates <dest> with a dein.vim marker; anything else succeeds
mkexe "$VIMBIN/git" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$FAKE_LOG_DIR/git.log"
_clone=
for _a in "$@"; do [ "$_a" = clone ] && _clone=1; done
if [ -n "$_clone" ]; then
    _last=
    for _a in "$@"; do case $_a in -*) ;; *) _last=$_a ;; esac; done
    mkdir -p "$_last/autoload"
    echo '" fake dein.vim' >"$_last/autoload/dein.vim"
fi
exit 0
EOF
# curl/wget: the dein installer behaves like the real one (asks vim/neovim;
# without a terminal it fails, with "vim" it moves ~/.vimrc away and writes a sample)
mkexe "$VIMBIN/curl" <<'EOF'
#!/bin/sh
printf 'curl %s\n' "$*" >>"$FAKE_LOG_DIR/download.log"
case "$*" in
    *installer.sh*)
        cat <<'EOT'
#!/bin/sh
printf 'Which editor do you use? [vim/neovim] '
if [ ! -t 0 ] || ! read -r _ans; then
    echo "Failed to generate 'none' file" >&2
    exit 1
fi
if [ "$_ans" = vim ] && [ -e "$HOME/.vimrc" ]; then
    mv "$HOME/.vimrc" "$HOME/.vimrc.pre-dein-vim"
    echo '" dein sample' >"$HOME/.vimrc"
fi
EOT
        ;;
    *) exit 22 ;;
esac
EOF
mkexe "$VIMBIN/wget" <<'EOF'
#!/bin/sh
printf 'wget %s\n' "$*" >>"$FAKE_LOG_DIR/download.log"
exit 4
EOF
mkexe "$VIMBIN/vim" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$FAKE_LOG_DIR/vim.log"
exit 0
EOF

SB=$(new_dir a13-home)
VIMLOG=$(new_dir vimlog)
VIMCWD=$(new_dir a13-cwd)
deploy_home "$SB"
if [ "$RC" -ne 0 ] || [ ! -L "$SB/.vimrc" ]; then
    fail "A13 precondition: deploy into the sandbox failed (exit $RC)"
    show "$LOG"
else
    _vimrc_before=$(readlink "$SB/.vimrc")
    DEIN="$SB/.cache/dein/repos/github.com/Shougo/dein.vim"
    for _run in 1 2; do
        : >"$VIMLOG/download.log"
        RC=0
        # cwd is a sandbox dir: an implementation may write temporary files there
        env -i HOME="$SB" PATH="$VIMBIN:$SYS_PATH" FAKE_LOG_DIR="$VIMLOG" TERM=dumb \
            make -C "$VIMCWD" -f "$HOME_DIR/Makefile" vim </dev/null >"$LOG" 2>&1 || RC=$?
        if [ "$RC" -eq 0 ]; then
            pass "A13 run $_run: make vim without a terminal exits 0"
        else
            fail "A13 run $_run: make vim without a terminal exit $RC"
            show "$LOG"
        fi
        if [ -L "$SB/.vimrc" ] && [ "$(readlink "$SB/.vimrc")" = "$_vimrc_before" ] \
            && [ ! -e "$SB/.vimrc.pre-dein-vim" ]; then
            pass "A13 run $_run: ~/.vimrc link unchanged, no .vimrc.pre-dein-vim"
        else
            fail "A13 run $_run: ~/.vimrc changed ($(ls -ld "$SB/.vimrc" 2>&1))"
        fi
        if [ -d "$DEIN" ]; then
            pass "A13 run $_run: dein.vim is in ~/.cache/dein/repos/github.com/Shougo/dein.vim"
        else
            fail "A13 run $_run: dein.vim is missing from ~/.cache/dein/repos/github.com/Shougo/dein.vim"
        fi
        if [ ! -s "$VIMLOG/download.log" ]; then
            pass "A13 run $_run: the dein installer is not downloaded"
        else
            fail "A13 run $_run: installer downloaded: $(head -n 1 "$VIMLOG/download.log")"
        fi
    done
    if grep -q 'recache_runtimepath' "$VIMLOG/vim.log" 2>/dev/null; then
        pass "A13 vim is run with dein#recache_runtimepath()"
    else
        fail "A13 dein#recache_runtimepath() was not run"
    fi
fi

# ==========================================================================
# A14 (L9): claude-mcp / agy-mcp shellenv with SHELL=fish
# ==========================================================================
section "A14 make claude-mcp / agy-mcp with SHELL=fish|zsh"

MCPBIN="$WORK/bin-mcp"
mkdir "$MCPBIN"
for _c in claude agy npx; do
    mkexe "$MCPBIN/$_c" <<EOF
#!/bin/sh
printf '%s PATH=%s args=%s\n' "$_c" "\$PATH" "\$*" >>"\$FAKE_LOG_DIR/mcp.log"
exit 0
EOF
done
MCPLOG=$(new_dir mcplog)
SB=$(new_dir a14-home)
for _t in claude-mcp agy-mcp; do
    for _s in fish zsh; do
        if [ "$_s" = fish ]; then _sv=$FISH_SHELL; else _sv=${ZSH:-/bin/zsh}; fi
        : >"$MCPLOG/mcp.log"
        : >"$MCPLOG/devbox.log"
        RC=0
        env -i HOME="$SB" SHELL="$_sv" PATH="$MCPBIN:$DBX:$SYS_PATH" FAKE_LOG_DIR="$MCPLOG" \
            FAKE_DEVBOX_MARK="$MARK" TERM=dumb \
            make -C "$ROOT_DIR" "$_t" </dev/null >"$LOG" 2>&1 || RC=$?
        _tool=${_t%-mcp}
        if [ "$RC" -eq 0 ] && ! grep -qiE 'syntax error|unexpected' "$LOG" \
            && grep -q "^$_tool .*$MARK" "$MCPLOG/mcp.log"; then
            pass "A14 make $_t, SHELL=$_s: shellenv applied, $_tool runs with the devbox PATH"
        else
            fail "A14 make $_t, SHELL=$_s: exit $RC (devbox saw: $(head -n 1 "$MCPLOG/devbox.log" 2>/dev/null | cut -c1-60))"
            show "$LOG"
        fi
    done
done

# ==========================================================================
# Sandbox guard: the repository is unchanged
# ==========================================================================
section "repository unchanged"
git -C "$ROOT_DIR" status --porcelain --untracked-files=all >"$WORK/repo-status.after" 2>/dev/null || true
if cmp -s "$REPO_STATUS_BEFORE" "$WORK/repo-status.after"; then
    pass "git status of the repository is unchanged by the tests"
else
    fail "the tests changed the repository"
    diff "$REPO_STATUS_BEFORE" "$WORK/repo-status.after" | sed 's/^/    | /' || true
fi

echo ""
echo "=== $PASS passed, $FAIL failed, $SKIP skipped ==="
[ "$FAIL" -eq 0 ]
