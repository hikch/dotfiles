#!/bin/sh
# Tests for home/bin/herdr-login.
#
# Spec: docs/SPEC-imac-herdr-login.md ("home/bin/herdr-login のふるまい", A3, A5)
#   1. HERDR_LOGIN_HC (default $HOME/.local/bin/hc) and HERDR_LOGIN_SSH_ADD
#      (default /usr/bin/ssh-add) replace the commands.
#   2. One log line at a time on stdout, each starting with
#      `date '+%Y-%m-%dT%H:%M:%S%z'` and a space.
#   3. SSH_AUTH_SOCK empty/unset -> "ssh_auth_sock=missing", no hc call, exit 2.
#      Set -> "ssh_auth_sock=set" (the value itself is not logged).
#   4. "$HERDR_LOGIN_SSH_ADD" --apple-load-keychain: "ssh_add=ok" or
#      "ssh_add=failed rc=<rc>", and go on. ssh-add stdout/stderr not logged.
#   5. "$HERDR_LOGIN_HC" server restart --fresh: ok -> "hc=restart ok", exit 0.
#   6. Else "hc=restart failed rc=<rc>", then "$HERDR_LOGIN_HC" server start:
#      ok -> "hc=start ok", exit 0; else "hc=start failed rc=<rc>", exit 1.
#   7. hc stdout/stderr may pass through (stub lines are ignored here).
#   8. No network; no other commands than these (and date).
#
# The hc and ssh-add stubs live in a mktemp directory and record every call.
# ssh-add prints an email-like key comment that must not reach the log.
# launchctl / ssh / curl / hc / ssh-add on PATH are guard stubs that record
# an unexpected call. Nothing real (hc, ssh-add, launchctl, network) is used.
set -eu

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd -P)
HOME_DIR=$(cd "$SCRIPT_DIR/.." && pwd -P)
IMPL="$HOME_DIR/bin/herdr-login"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT INT TERM
WORK=$(cd -P "$WORK" && pwd -P)

STUB="$WORK/stubs"
GUARD="$WORK/guard"
CTL="$WORK/ctl"
OUT="$WORK/out.log"
ERR="$WORK/err.log"
mkdir "$STUB" "$GUARD" "$CTL" "$WORK/home"

export HOME="$WORK/home"
export HL_STUB_CTL="$CTL"
export PATH="$GUARD:$PATH"

EMAIL="secret.person+herdr@example.invalid"
SOCK_VALUE="$WORK/agent.SOCKVALUE-7f3a9c"
TS_RE='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}[+-][0-9]{4} '

PASS=0
FAIL=0

pass() {
    PASS=$((PASS + 1))
    echo "  ok: $1"
}

fail() {
    FAIL=$((FAIL + 1))
    echo "  FAIL: $1"
}

check() { # check <label> <command...>
    _label=$1
    shift
    if "$@"; then pass "$_label"; else fail "$_label"; fi
}

# ======================================================================= stubs
# hc: records "$*" per call; rc from ctl/hc_restart_rc or ctl/hc_start_rc.
cat >"$STUB/hc" <<'EOF'
#!/bin/sh
ctl=${HL_STUB_CTL:?}
printf '%s\n' "$*" >>"$ctl/hc_calls"
echo "hc-stub: stdout $*"
echo "hc-stub: stderr $*" >&2
case "$*" in
    "server restart --fresh") rc=$(cat "$ctl/hc_restart_rc" 2>/dev/null || echo 0) ;;
    "server start") rc=$(cat "$ctl/hc_start_rc" 2>/dev/null || echo 0) ;;
    *) rc=99 ;;
esac
exit "$rc"
EOF

# ssh-add: records "$*" per call; prints key comments with an email; rc from ctl.
cat >"$STUB/ssh-add" <<'EOF'
#!/bin/sh
ctl=${HL_STUB_CTL:?}
printf '%s\n' "$*" >>"$ctl/ssh_add_calls"
echo "256 SHA256:AbCdEfGhIjKlMnOpQrStUvWxYz0123456789abcdefg secret.person+herdr@example.invalid (ED25519)"
echo "Identity added: /Users/someone/.ssh/id_ed25519 (secret.person+herdr@example.invalid)" >&2
exit "$(cat "$ctl/ssh_add_rc" 2>/dev/null || echo 0)"
EOF

for _c in launchctl ssh curl hc ssh-add nc; do
    cat >"$GUARD/$_c" <<'EOF'
#!/bin/sh
printf '%s %s\n' "$(basename "$0")" "$*" >>"${HL_STUB_CTL:?}/unexpected"
exit 97
EOF
done

chmod +x "$STUB"/* "$GUARD"/*

# ===================================================================== helpers
RUN_RC=0
# run_login <sock: unset|empty|set> [default-hc]
run_login() {
    rm -f "$CTL/hc_calls" "$CTL/ssh_add_calls" "$OUT" "$ERR"
    RUN_RC=0
    (
        unset SSH_AUTH_SOCK HERDR_LOGIN_HC HERDR_LOGIN_SSH_ADD
        case "$1" in
            empty) export SSH_AUTH_SOCK="" ;;
            set) export SSH_AUTH_SOCK="$SOCK_VALUE" ;;
        esac
        if [ "${2:-}" != "default-hc" ]; then export HERDR_LOGIN_HC="$STUB/hc"; fi
        export HERDR_LOGIN_SSH_ADD="$STUB/ssh-add"
        exec "$IMPL"
    ) >"$OUT" 2>"$ERR" || RUN_RC=$?
}

scenario() { # scenario <name> <ssh_add_rc> <restart_rc> <start_rc>
    echo ""
    echo "--- $1 ---"
    echo "$2" >"$CTL/ssh_add_rc"
    echo "$3" >"$CTL/hc_restart_rc"
    echo "$4" >"$CTL/hc_start_rc"
}

# log messages: stdout lines with the time prefix, prefix removed
messages() {
    grep -E "$TS_RE" "$OUT" 2>/dev/null | sed -E "s/$TS_RE//" || true
}

# messages_are <line>...: the logged messages are exactly these, in this order
messages_are() {
    _want=$(printf '%s\n' "$@")
    _got=$(messages)
    [ "$_got" = "$_want" ]
}

# every stdout line that is not from the hc stub has the time prefix
all_lines_stamped() {
    ! grep -v '^hc-stub: ' "$OUT" | grep -qvE "$TS_RE"
}

# the time prefix is close to now (same date, local zone offset)
stamp_is_now() {
    _first=$(grep -E "$TS_RE" "$OUT" | head -n 1)
    _stamp=${_first%% *}
    _today=$(date '+%Y-%m-%dT')
    _zone=$(date '+%z')
    # quoted patterns in case are literal (no regex: %z contains '+')
    case "$_stamp" in
        "$_today"*"$_zone") return 0 ;;
    esac
    return 1
}

calls_are() { # calls_are <file> <line>...: recorded calls are exactly these
    _f=$1
    shift
    [ -f "$_f" ] || return 1
    _want=$(printf '%s\n' "$@")
    [ "$(cat "$_f")" = "$_want" ]
}

no_calls() { [ ! -s "$1" ]; }

absent_all() { # <text>: not in stdout or stderr (case-insensitive)
    ! grep -qiF -- "$1" "$OUT" "$ERR"
}

show_output() {
    echo "    | stdout:"
    sed 's/^/    |   /' "$OUT"
    echo "    | stderr:"
    sed 's/^/    |   /' "$ERR"
}

common_secret_checks() { # <prefix>
    check "$1: email from ssh-add not in stdout/stderr" absent_all "$EMAIL"
    check "$1: no '@example.invalid' anywhere in the output" absent_all "@example.invalid"
    check "$1: ssh-add key fingerprint not in the output" absent_all "SHA256:AbCdEf"
    check "$1: ssh-add 'Identity added' not in the output" absent_all "Identity added"
    check "$1: SSH_AUTH_SOCK value not in the output" absent_all "SOCKVALUE-7f3a9c"
    check "$1: log lines start with the time and a space" all_lines_stamped
}

echo "Work dir: $WORK"
echo "Impl:     $IMPL"
if [ ! -f "$IMPL" ]; then
    echo "(herdr-login is not there yet; the tests below are expected to fail)"
fi

check "herdr-login exists and is executable" test -x "$IMPL"
check "sh -n herdr-login" sh -n "$IMPL"
check "first line is #!/bin/sh" eval '[ "$(head -n 1 "$IMPL" 2>/dev/null)" = "#!/bin/sh" ]'
check "has 'set -eu'" grep -qE '^[[:space:]]*set -eu([[:space:]]|$)' "$IMPL"

# ================================================ (a) SSH_AUTH_SOCK unset
scenario "(a) SSH_AUTH_SOCK unset -> missing, exit 2, no hc" 0 0 0
run_login unset
check "a: exit status 2" test "$RUN_RC" -eq 2
check "a: log is exactly 'ssh_auth_sock=missing'" messages_are "ssh_auth_sock=missing"
check "a: hc not called" no_calls "$CTL/hc_calls"
check "a: ssh-add not called (ends at step 3)" no_calls "$CTL/ssh_add_calls"
check "a: time prefix is now, local zone" stamp_is_now
check "a: log lines start with the time and a space" all_lines_stamped
[ "$RUN_RC" -eq 2 ] || show_output

# ================================================ (b) SSH_AUTH_SOCK empty
scenario "(b) SSH_AUTH_SOCK empty -> missing, exit 2, no hc" 0 0 0
run_login empty
check "b: exit status 2" test "$RUN_RC" -eq 2
check "b: log is exactly 'ssh_auth_sock=missing'" messages_are "ssh_auth_sock=missing"
check "b: hc not called" no_calls "$CTL/hc_calls"
check "b: ssh-add not called (ends at step 3)" no_calls "$CTL/ssh_add_calls"
[ "$RUN_RC" -eq 2 ] || show_output

# ================================================ (c) all ok: restart succeeds
scenario "(c) ssh-add ok, restart ok -> exit 0" 0 0 0
run_login set
check "c: exit status 0" test "$RUN_RC" -eq 0
check "c: log is sock set, ssh_add ok, restart ok (in order)" \
    messages_are "ssh_auth_sock=set" "ssh_add=ok" "hc=restart ok"
check "c: ssh-add called once with --apple-load-keychain" \
    calls_are "$CTL/ssh_add_calls" "--apple-load-keychain"
check "c: hc called once: server restart --fresh (no start)" \
    calls_are "$CTL/hc_calls" "server restart --fresh"
check "c: time prefix is now, local zone" stamp_is_now
common_secret_checks c
[ "$RUN_RC" -eq 0 ] || show_output

# ================================================ (d) ssh-add fails, go on
scenario "(d) ssh-add fails (rc 3) -> logged, continues, restart ok -> exit 0" 3 0 0
run_login set
check "d: exit status 0" test "$RUN_RC" -eq 0
check "d: log is sock set, ssh_add failed rc=3, restart ok (in order)" \
    messages_are "ssh_auth_sock=set" "ssh_add=failed rc=3" "hc=restart ok"
check "d: ssh-add called once with --apple-load-keychain" \
    calls_are "$CTL/ssh_add_calls" "--apple-load-keychain"
check "d: hc still called: server restart --fresh" \
    calls_are "$CTL/hc_calls" "server restart --fresh"
common_secret_checks d
[ "$RUN_RC" -eq 0 ] || show_output

# ================================================ (e) restart fails, start ok
scenario "(e) restart fails (rc 4) -> start ok -> exit 0" 0 4 0
run_login set
check "e: exit status 0" test "$RUN_RC" -eq 0
check "e: log is sock set, ssh_add ok, restart failed rc=4, start ok (in order)" \
    messages_are "ssh_auth_sock=set" "ssh_add=ok" "hc=restart failed rc=4" "hc=start ok"
check "e: hc calls: server restart --fresh, then server start" \
    calls_are "$CTL/hc_calls" "server restart --fresh" "server start"
common_secret_checks e
[ "$RUN_RC" -eq 0 ] || show_output

# ================================================ (f) both fail
scenario "(f) restart fails (rc 4), start fails (rc 5) -> exit 1" 0 4 5
run_login set
check "f: exit status 1" test "$RUN_RC" -eq 1
check "f: log is sock set, ssh_add ok, restart failed rc=4, start failed rc=5 (in order)" \
    messages_are "ssh_auth_sock=set" "ssh_add=ok" "hc=restart failed rc=4" "hc=start failed rc=5"
check "f: hc calls: server restart --fresh, then server start" \
    calls_are "$CTL/hc_calls" "server restart --fresh" "server start"
common_secret_checks f
[ "$RUN_RC" -eq 1 ] || show_output

# ================================================ (g) everything fails
scenario "(g) ssh-add fails (rc 6), restart (rc 4) and start (rc 5) fail -> exit 1" 6 4 5
run_login set
check "g: exit status 1" test "$RUN_RC" -eq 1
check "g: log has all four failures in order" \
    messages_are "ssh_auth_sock=set" "ssh_add=failed rc=6" "hc=restart failed rc=4" "hc=start failed rc=5"
check "g: hc calls: server restart --fresh, then server start" \
    calls_are "$CTL/hc_calls" "server restart --fresh" "server start"
common_secret_checks g

# ================================================ (h) default hc path
scenario "(h) HERDR_LOGIN_HC unset -> \$HOME/.local/bin/hc" 0 0 0
mkdir -p "$HOME/.local/bin"
cp "$STUB/hc" "$HOME/.local/bin/hc"
chmod +x "$HOME/.local/bin/hc"
run_login set default-hc
check "h: exit status 0" test "$RUN_RC" -eq 0
check "h: \$HOME/.local/bin/hc called: server restart --fresh" \
    calls_are "$CTL/hc_calls" "server restart --fresh"
check "h: log ends with hc=restart ok" \
    messages_are "ssh_auth_sock=set" "ssh_add=ok" "hc=restart ok"
rm -f "$HOME/.local/bin/hc"

# ====================================================== other commands guard
echo ""
echo "--- (z) no other commands (launchctl, ssh, curl, nc, hc/ssh-add from PATH) ---"
if [ -s "$CTL/unexpected" ]; then
    fail "z: unexpected commands were run:"
    sed 's/^/    | /' "$CTL/unexpected"
else
    pass "z: only the stubbed hc and ssh-add were run"
fi

echo ""
echo "=== $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ]
