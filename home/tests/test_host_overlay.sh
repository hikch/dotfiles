#!/bin/sh
# Host overlay tests for home/Makefile deploy.
#
# Spec: docs/specs/devbox-intel-host-lock.md
#   - Interface: `HOME=$SANDBOX make -C home deploy HOST=<host> [HOSTS_DIR=<dir>]`
#     host overlay lives at $(HOSTS_DIR)/$(HOST)/CANDIDATES_HOST
#   - Acceptance 2: HOST=iMac-2020 -> devbox global link points to hosts/iMac-2020/...,
#     any other host -> home/.local/share/devbox/global/default
#   - Acceptance 3: deploy is idempotent; an existing shared link is replaced
#     by the host-side link on iMac-2020.
#
# Only sandbox directories created by mktemp are used as HOME / HOSTS_DIR.
# The real $HOME and the repository's hosts/ are never written.
set -eu

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd -P)
HOME_DIR=$(cd "$SCRIPT_DIR/.." && pwd -P)
ROOT_DIR=$(cd "$HOME_DIR/.." && pwd -P)

DEVBOX_REL=".local/share/devbox/global/default"
SHARED_DEVBOX="$HOME_DIR/$DEVBOX_REL"
IMAC_DEVBOX="$ROOT_DIR/hosts/iMac-2020/$DEVBOX_REL"

# A PARTIAL_LINKS item other than devbox (see test_deploy.sh), used for the fake host
FAKE_REL=".config/herdr"
SHARED_FAKE_ITEM="$HOME_DIR/$FAKE_REL"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT INT TERM
# Normalize (macOS: /var -> /private/var) so it matches pwd -P paths from new_sandbox
WORK=$(cd -P "$WORK" && pwd -P)

LOG="$WORK/deploy.log"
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

# new_sandbox <name> -> prints path of a fresh empty HOME
new_sandbox() {
    mkdir "$WORK/$1"
    (cd "$WORK/$1" && pwd -P)
}

# deploy <sandbox> <make args...>
deploy() {
    _sb=$1
    shift
    case "$_sb" in
        "$WORK"/*) ;;
        *) echo "refusing to deploy outside the sandbox: $_sb"; exit 2 ;;
    esac
    if HOME="$_sb" make -C "$HOME_DIR" deploy "$@" >"$LOG" 2>&1; then
        return 0
    fi
    echo "  make deploy $* failed:"
    sed 's/^/    | /' "$LOG"
    return 1
}

# physical path of a directory, or empty if it cannot be resolved
resolve_dir() {
    (cd -P "$1" 2>/dev/null && pwd -P) || true
}

# assert_link_to <sandbox> <relpath> <expected dir> <label>
assert_link_to() {
    _link="$1/$2"
    if [ ! -L "$_link" ]; then
        fail "$4: ~/$2 is not a symlink"
        return 0
    fi
    _expected=$(resolve_dir "$3")
    _actual=$(resolve_dir "$_link")
    if [ -z "$_expected" ]; then
        fail "$4: expected target does not exist: $3"
    elif [ "$_actual" = "$_expected" ]; then
        pass "$4"
    else
        fail "$4: ~/$2 -> '$(readlink "$_link")' (resolved '$_actual'), expected '$_expected'"
    fi
}

# snapshot <sandbox> <outfile>: every symlink in the sandbox with its raw target
snapshot() {
    (cd "$1" && find . -type l | LC_ALL=C sort | while IFS= read -r _l; do
        printf '%s -> %s\n' "$_l" "$(readlink "$_l")"
    done) >"$2"
}

# assert_idempotent <sandbox> <label> <make args...>: deploy twice, compare snapshots
assert_idempotent() {
    _sb=$1
    _label=$2
    shift 2
    if ! deploy "$_sb" "$@"; then
        fail "$_label: first deploy failed"
        return 0
    fi
    snapshot "$_sb" "$WORK/snap1"
    if ! deploy "$_sb" "$@"; then
        fail "$_label: second deploy failed"
        return 0
    fi
    snapshot "$_sb" "$WORK/snap2"
    if cmp -s "$WORK/snap1" "$WORK/snap2"; then
        pass "$_label"
    else
        fail "$_label: symlinks differ after second deploy"
        diff "$WORK/snap1" "$WORK/snap2" | sed 's/^/    | /' || true
    fi
}

echo "Work dir: $WORK"
echo "DOTPATH:  $HOME_DIR"

# ========== (a) HOST=iMac-2020 -> host-side devbox ==========
echo ""
echo "--- (a) HOST=iMac-2020 uses hosts/iMac-2020 devbox global ---"
SB=$(new_sandbox imac)
if deploy "$SB" HOST=iMac-2020; then
    assert_link_to "$SB" "$DEVBOX_REL" "$IMAC_DEVBOX" "iMac-2020: devbox global -> hosts/iMac-2020"
    assert_link_to "$SB" "$FAKE_REL" "$SHARED_FAKE_ITEM" "iMac-2020: other PARTIAL_LINKS stay shared ($FAKE_REL)"
else
    fail "iMac-2020: deploy failed"
fi

# ========== (b) other host names -> shared devbox ==========
echo ""
echo "--- (b) other hosts use home/ devbox global ---"
for H in MacBookAir2025 no-such-host-xyz; do
    SB=$(new_sandbox "other-$H")
    if deploy "$SB" HOST="$H"; then
        assert_link_to "$SB" "$DEVBOX_REL" "$SHARED_DEVBOX" "$H: devbox global -> home/"
    else
        fail "$H: deploy failed"
    fi
done

# ========== (c) fake host via HOSTS_DIR ==========
echo ""
echo "--- (c) fake host in HOSTS_DIR overrides a PARTIAL_LINKS item ---"
FAKE_HOSTS=$(new_sandbox fake-hosts)
mkdir -p "$FAKE_HOSTS/fakehost/$FAKE_REL"
echo "fake overlay" >"$FAKE_HOSTS/fakehost/$FAKE_REL/marker"
echo "$FAKE_REL" >"$FAKE_HOSTS/fakehost/CANDIDATES_HOST"
SB=$(new_sandbox fake)
if deploy "$SB" HOST=fakehost HOSTS_DIR="$FAKE_HOSTS"; then
    assert_link_to "$SB" "$FAKE_REL" "$FAKE_HOSTS/fakehost/$FAKE_REL" "fakehost: $FAKE_REL -> HOSTS_DIR/fakehost"
    assert_link_to "$SB" "$DEVBOX_REL" "$SHARED_DEVBOX" "fakehost: devbox global (not in CANDIDATES_HOST) -> home/"
    # HOSTS_DIR must replace the default hosts/ dir: iMac-2020 is not in the fake dir
    SB2=$(new_sandbox fake-imac)
    if deploy "$SB2" HOST=iMac-2020 HOSTS_DIR="$FAKE_HOSTS"; then
        assert_link_to "$SB2" "$DEVBOX_REL" "$SHARED_DEVBOX" "HOSTS_DIR without iMac-2020: devbox global -> home/"
    else
        fail "HOSTS_DIR without iMac-2020: deploy failed"
    fi
else
    fail "fakehost: deploy failed"
fi

# ========== (d) idempotency ==========
echo ""
echo "--- (d) deploying twice gives the same result ---"
SB=$(new_sandbox idem-imac)
assert_idempotent "$SB" "iMac-2020: second deploy identical" HOST=iMac-2020
assert_link_to "$SB" "$DEVBOX_REL" "$IMAC_DEVBOX" "iMac-2020: devbox global still -> hosts/iMac-2020 after 2 deploys"
SB=$(new_sandbox idem-other)
assert_idempotent "$SB" "MacBookAir2025: second deploy identical" HOST=MacBookAir2025
assert_link_to "$SB" "$DEVBOX_REL" "$SHARED_DEVBOX" "MacBookAir2025: devbox global still -> home/ after 2 deploys"
SB=$(new_sandbox idem-fake)
assert_idempotent "$SB" "fakehost: second deploy identical" HOST=fakehost HOSTS_DIR="$FAKE_HOSTS"
assert_link_to "$SB" "$FAKE_REL" "$FAKE_HOSTS/fakehost/$FAKE_REL" "fakehost: $FAKE_REL still -> HOSTS_DIR/fakehost after 2 deploys"

# ========== (e) existing shared link is replaced on iMac-2020 ==========
echo ""
echo "--- (e) existing shared link is switched to the host side ---"
SB=$(new_sandbox switch)
if deploy "$SB" HOST=MacBookAir2025; then
    assert_link_to "$SB" "$DEVBOX_REL" "$SHARED_DEVBOX" "precondition: shared devbox link exists"
    if deploy "$SB" HOST=iMac-2020; then
        assert_link_to "$SB" "$DEVBOX_REL" "$IMAC_DEVBOX" "iMac-2020 over shared link: devbox global -> hosts/iMac-2020"
        if [ ! -e "$SHARED_DEVBOX/default" ] && [ ! -L "$SHARED_DEVBOX/default" ]; then
            pass "no nested link created inside home/$DEVBOX_REL"
        else
            fail "a nested 'default' link was created inside home/$DEVBOX_REL"
        fi
    else
        fail "iMac-2020 over shared link: deploy failed"
    fi
else
    fail "precondition: deploy HOST=MacBookAir2025 failed"
fi

echo ""
echo "=== $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ]
