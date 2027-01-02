#!/bin/sh
# Tests for home/bin/wifi-monitor.
#
# Spec: specs/imac-wifi-monitor.md
#   - Interface: wifi-monitor calls curl, netstat, nettop, networksetup,
#     system_profiler, sysctl, pgrep, ifconfig and date from PATH.
#     Env: WIFI_MONITOR_STATE_DIR, WIFI_MONITOR_WEBHOOK_ENV, WIFI_MONITOR_MIN_MBPS.
#     Discord is also sent with curl.
#   - Acceptance 2: one valid JSON line with every item, no SSID/BSSID/IP/MAC.
#   - Acceptance 3: "low" notified once after 2 consecutive lows, not again within
#     6 hours; "recovery" notified once; no webhook.env -> still exits 0.
#     "Low" is decided by the total Wi-Fi receive rate during the measurement
#     (wifi_rx_mbps = Wi-Fi bytes_in * 8 / curl seconds / 1e6), not by the curl
#     speed: a low curl speed with enough Wi-Fi receive (e.g. Transmission) is
#     not low. A failed measurement, or no Wi-Fi receive amount, counts as low
#     (no Wi-Fi rows, rows gone before/after the measurement, or a counter reset
#     where the value after is smaller than before: wifi_rx_mbps is null).
#   - Acceptance 4: boot time changed -> diff since previous run is null;
#     logs older than 31 days are removed.
#
# JSON key names are mostly not fixed by the SPEC, so the checks look at values
# (injected through the stubs) rather than key names. Exceptions: the curl speed
# is looked up under a key containing "mbps", the Transmission state under a key
# containing "transmission", and the Wi-Fi receive total at .speed.wifi_rx_mbps
# (named by the SPEC; null when it cannot be taken).
#
# Wi-Fi rx rates used below (bytes_in during the measurement / curl seconds):
#   default delta 5123456 B: fast (0.25 s) -> 163.950592, slow (12.5 s) -> 3.27901184
#
# Every command listed above is replaced by a stub placed first in PATH.
# HOME, the state dir and webhook.env live in a mktemp directory.
# No real network access is made (unknown curl URLs are refused and reported).
set -eu

if [ "$(uname -s)" != Darwin ]; then
    echo "skip: test_wifi_monitor.sh (wifi-monitor is macOS only: it uses networksetup)"
    exit 0
fi

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd -P)
HOME_DIR=$(cd "$SCRIPT_DIR/.." && pwd -P)
IMPL="$HOME_DIR/bin/wifi-monitor"

JQ=$(command -v jq || true)
if [ -z "$JQ" ]; then
    echo "FAIL: jq is required to run these tests"
    exit 1
fi

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT INT TERM
WORK=$(cd -P "$WORK" && pwd -P)

STUB="$WORK/stubs"
CTL="$WORK/ctl"
RUNLOG="$WORK/run.log"
mkdir "$STUB" "$CTL" "$WORK/home"

export HOME="$WORK/home"
export TZ=Asia/Tokyo
export WFM_STUB_CTL="$CTL"
export PATH="$STUB:$PATH"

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

# ---------------------------------------------------------------- fixed values
WEBHOOK_URL="https://discord.invalid/api/webhooks/123456/test-token"
SSID="SecretHomeNet"
NEIGHBOR_SSID="NeighborNet"
BSSID="12:34:56:78:9a:bc"
NEIGHBOR_BSSID="de:ad:be:ef:00:01"
WIFI_MAC="a4:83:e7:12:34:56"
EN0_MAC="3c:22:fb:00:00:01"
EN1_MAC="82:1a:2b:3c:4d:5e"
AWDL_MAC="5e:aa:bb:cc:dd:ee"
WIFI_IP="192.168.10.23"
TS_IP="100.101.102.103"
ROUTER_IP="192.168.10.1"
BOOT1=1766880000
BOOT2=1766990000

# measurement deltas injected by the netstat stub (after - before)
D_WIFI_IN=5123456 # default; a scenario can change it with set_wifi_in
D_WIFI_OUT=234567
D_LO=7770001
D_UTUN_IN=3500   # utun0 1000 + utun3 2500
D_UTUN_OUT=1000  # utun0 400 + utun3 600
D_EN1_IN=9999991 # decoy: a non-Wi-Fi interface named en1
K_STEP=40000000  # counter growth between two runs (netstat_k)

# ======================================================================= stubs
cat >"$STUB/curl" <<'EOF'
#!/bin/sh
ctl=${WFM_STUB_CTL:?}
n=$(( $(/bin/cat "$ctl/curl_n" 2>/dev/null || echo 0) + 1 ))
echo "$n" >"$ctl/curl_n"
log="$ctl/curl.$n"
: >"$log"
for a in "$@"; do printf '%s\n' "$a" >>"$log"; done
url="" out="" wfmt=""
add_data() {
    case "$1" in
        @-) /bin/cat >>"$log" ;;
        @*) [ -f "${1#@}" ] && /bin/cat "${1#@}" >>"$log" ;;
        *) : ;;
    esac
}
while [ $# -gt 0 ]; do
    case "$1" in
        --output) out=$2; shift 2 ;;
        --write-out) wfmt=$2; shift 2 ;;
        --data|--data-raw|--data-binary|--data-ascii|--data-urlencode|--json|--form|--form-string)
            add_data "$2"; shift 2 ;;
        --url) url=$2; shift 2 ;;
        --max-time|--connect-timeout|--retry|--retry-delay|--retry-max-time|--header|--request|--user-agent|--config|--user|--speed-time|--speed-limit|--limit-rate|--resolve|--proto)
            shift 2 ;;
        --*) shift ;;
        http://*|https://*) url=$1; shift ;;
        -o?*) out=${1#-o}; shift ;;
        -w?*) wfmt=${1#-w}; shift ;;
        -o|-[!-]*o) out=$2; shift 2 ;;
        -w|-[!-]*w) wfmt=$2; shift 2 ;;
        -d|-F|-[!-]*d|-[!-]*F) add_data "$2"; shift 2 ;;
        -[mHXAKuYyC]|-[!-]*[mHXAKuYyC]) shift 2 ;;
        *) shift ;;
    esac
done
case "$wfmt" in @*) wfmt=$(/bin/cat "${wfmt#@}" 2>/dev/null || true) ;; esac

writeout() { # code size time speed exitcode errmsg
    [ -n "$wfmt" ] || return 0
    json="{\"http_code\":$1,\"response_code\":$1,\"size_download\":$2,\"time_total\":$3,\"speed_download\":$4,\"exitcode\":$5,\"errormsg\":\"$6\"}"
    r=$(printf '%s' "$wfmt" | /usr/bin/sed \
        -e "s/%{http_code}/$1/g" -e "s/%{response_code}/$1/g" \
        -e "s/%{size_download}/$2/g" -e "s/%{time_total}/$3/g" \
        -e "s/%{speed_download}/$4/g" -e "s/%{exitcode}/$5/g" \
        -e "s/%{errormsg}/$6/g")
    case "$r" in *%{json}*) r=$(printf '%s' "$r" | /usr/bin/sed "s/%{json}/$json/g") ;; esac
    printf '%b' "$r"
}

body() { # bytes
    if [ -z "$out" ]; then
        /bin/dd if=/dev/zero bs=1000 count=$(($1 / 1000)) 2>/dev/null
    elif [ "$out" != "/dev/null" ]; then
        /bin/dd if=/dev/zero of="$out" bs=1000 count=$(($1 / 1000)) 2>/dev/null
    fi
}

case "$url" in
    https://speed.cloudflare.com/__down*)
        echo "$url" >>"$ctl/speed_urls"
        mode=$(/bin/cat "$ctl/speed_mode" 2>/dev/null || echo fast)
        case "$mode" in
            fast) body 5000000; writeout 200 5000000 0.250000 20000000 0 ""; rc=0 ;;
            slow) body 5000000; writeout 200 5000000 12.500000 400000 0 ""; rc=0 ;;
            *)    body 1234000; writeout 000 1234000 30.001000 41133 28 "Operation timed out"
                  echo "curl: (28) Operation timed out after 30001 milliseconds" >&2; rc=28 ;;
        esac
        echo done >"$ctl/measured"
        exit "$rc"
        ;;
esac

if [ -n "$url" ] && [ "$url" = "$(/bin/cat "$ctl/webhook_url" 2>/dev/null || true)" ]; then
    echo "$n" >>"$ctl/discord_calls"
    /bin/cp "$log" "$ctl/discord.last"
    /bin/cp "$log" "$ctl/discord.$(/usr/bin/wc -l <"$ctl/discord_calls" | /usr/bin/tr -d ' ')"
    writeout 204 0 0.1 0 0 ""
    exit 0
fi

echo "curl.$n url=$url" >>"$ctl/unexpected"
echo "curl: (7) stub refuses network access" >&2
exit 7
EOF

cat >"$STUB/netstat" <<'EOF'
#!/bin/sh
ctl=${WFM_STUB_CTL:?}
k=$(/bin/cat "$ctl/netstat_k" 2>/dev/null || echo 0)
if [ -f "$ctl/measured" ]; then a=1; else a=0; fi
wd=$(/bin/cat "$ctl/wifi_in_d" 2>/dev/null || echo 5123456)
nw=$(/bin/cat "$ctl/no_wifi" 2>/dev/null || echo 0)
echo "$*" >>"$ctl/netstat_args"
filter="" prev=""
for x in "$@"; do
    [ "$prev" = "-I" ] && filter=$x
    prev=$x
done
fmt='%-6s %5s %-12s %-17s %8s %5s %12s %8s %5s %12s %5s\n'
printf "$fmt" Name Mtu Network Address Ipkts Ierrs Ibytes Opkts Oerrs Obytes Coll
row() { # name mtu network address errs ibytes obytes
    if [ -n "$filter" ] && [ "$filter" != "$1" ]; then return 0; fi
    printf "$fmt" "$1" "$2" "$3" "$4" 1000 "$5" "$6" 1000 "$5" "$7" "$5"
}
lo=$((600000000 + k + a * 7770001))
w_in=$((2000000000 + k + a * wd))
w_out=$((300000000 + k + a * 234567))
e1_in=$((900000000 + k + a * 9999991))
e1_out=$((800000000 + k + a * 8888881))
u0_in=$((1000000 + k + a * 1000)); u0_out=$((1100000 + k + a * 400))
u3_in=$((2000000 + k + a * 2500)); u3_out=$((2100000 + k + a * 600))
row lo0 16384 '<Link#1>' '' 0 "$lo" "$lo"
row lo0 16384 127 localhost - "$lo" "$lo"
row lo0 16384 ::1/128 ::1 - "$lo" "$lo"
row en0 1500 '<Link#4>' 3c:22:fb:00:00:01 0 11111 22222
row en1 1500 '<Link#5>' 82:1a:2b:3c:4d:5e 0 "$e1_in" "$e1_out"
# no_wifi: 1 = never, after = only after the measurement, before = only before it
show_wifi=1
case "$nw" in
    1) show_wifi=0 ;;
    after) [ "$a" = 1 ] && show_wifi=0 ;;
    before) [ "$a" = 0 ] && show_wifi=0 ;;
esac
if [ "$show_wifi" = 1 ]; then
    row en7 1500 '<Link#11>' a4:83:e7:12:34:56 0 "$w_in" "$w_out"
    row en7 1500 192.168.10 192.168.10.23 - "$w_in" "$w_out"
    row en7 1500 fe80::1c2b:3 fe80:b::1c2b:3d4e - "$w_in" "$w_out"
fi
row awdl0 1500 '<Link#12>' 5e:aa:bb:cc:dd:ee 0 5000 5000
row utun0 1380 '<Link#13>' '' 0 "$u0_in" "$u0_out"
row utun0 1380 fe80::abcd: fe80:d::abcd:1 - "$u0_in" "$u0_out"
row utun3 1280 '<Link#16>' '' 0 "$u3_in" "$u3_out"
row utun3 1280 100.64/10 100.101.102.103 - "$u3_in" "$u3_out"
exit 0
EOF

cat >"$STUB/nettop" <<'EOF'
#!/bin/sh
ctl=${WFM_STUB_CTL:?}
echo "$*" >>"$ctl/nettop_args"
echo "time,,bytes_in,bytes_out,"
echo "FirstSampleOnly.1,999999999,5,"
echo "Transmission.4321,40583482415,83233797326,"
echo "mDNSResponder.282,336428929,132428350,"
echo "BigSyncer.222,123,4,"
echo "time,,bytes_in,bytes_out,"
echo "SafariX.555,100000,3000,"
echo "Transmission.4321,6000000,120000,"
echo "SixthProc.666,99999,100,"
echo "FirstSampleOnly.1,0,0,"
echo "Chrome Helper.333,300000,2000,"
echo "BigSyncer.222,9000000,45000,"
echo "mDNSResponder.282,0,0,"
echo "tailscaled.444,200000,7123,"
exit 0
EOF

cat >"$STUB/networksetup" <<'EOF'
#!/bin/sh
case "$*" in
    *-listallhardwareports*)
        cat <<'OUT'

Hardware Port: Ethernet
Device: en0
Ethernet Address: 3c:22:fb:00:00:01

Hardware Port: Thunderbolt 1
Device: en1
Ethernet Address: 82:1a:2b:3c:4d:5e

Hardware Port: Thunderbolt Bridge
Device: bridge0
Ethernet Address: 82:1a:2b:3c:4d:60

Hardware Port: Wi-Fi
Device: en7
Ethernet Address: a4:83:e7:12:34:56

VLAN Configurations
===================
OUT
        ;;
esac
exit 0
EOF

cat >"$STUB/system_profiler" <<'EOF'
#!/bin/sh
case "$*" in
    *SPAirPortDataType*)
        cat <<'OUT'
Wi-Fi:

      Software Versions:
          CoreWLAN: 16.0 (1657)
          IO80211_Driver_Version: 1300.6
      Interfaces:
        en7:
          Card Type: Wi-Fi  (0x14E4, 0x7BF)
          Firmware Version: wl0: Jul 10 2023 12:19:41 version 18.20.439.0.7.8.171
          MAC Address: a4:83:e7:12:34:56
          Locale: FCC
          Country Code: JP
          Supported PHY Modes: 802.11 a/b/g/n/ac/ax
          Supported Channels: 1 (2GHz), 6 (2GHz), 36 (5GHz), 149 (5GHz)
          Wake On Wireless: Supported
          AirDrop: Supported
          Status: Connected
          Current Network Information:
            SecretHomeNet:
              PHY Mode: 802.11ax
              BSSID: 12:34:56:78:9a:bc
              Channel: 149 (5GHz, 80MHz)
              Country Code: JP
              Network Type: Infrastructure
              Security: WPA2 Personal
              Signal / Noise: -58 dBm / -93 dBm
              Transmit Rate: 864
              MCS Index: 9
              IP Address: 192.168.10.23
              Router: 192.168.10.1
          Other Local Wi-Fi Networks:
            NeighborNet:
              PHY Mode: 802.11n
              BSSID: de:ad:be:ef:00:01
              Channel: 6
              Network Type: Infrastructure
              Security: WPA2 Personal
              Signal / Noise: -80 dBm / -95 dBm
        awdl0:
          MAC Address: 5e:aa:bb:cc:dd:ee
          Supported PHY Modes: 802.11 a/b/g/n/ac/ax
          Status: Inactive
OUT
        ;;
esac
exit 0
EOF

cat >"$STUB/sysctl" <<'EOF'
#!/bin/sh
ctl=${WFM_STUB_CTL:?}
case "$*" in
    *kern.boottime*)
        b=$(/bin/cat "$ctl/boottime")
        v="{ sec = $b, usec = 123456 } Sun Dec 28 09:00:00 2025"
        case " $* " in
            *" -n "*) echo "$v" ;;
            *) echo "kern.boottime: $v" ;;
        esac
        exit 0
        ;;
esac
exec /usr/sbin/sysctl "$@"
EOF

cat >"$STUB/pgrep" <<'EOF'
#!/bin/sh
ctl=${WFM_STUB_CTL:?}
case "$*" in
    *Transmission*)
        if [ "$(/bin/cat "$ctl/transmission" 2>/dev/null || echo 0)" = 1 ]; then
            echo 4321
            exit 0
        fi
        ;;
esac
exit 1
EOF

cat >"$STUB/ifconfig" <<'EOF'
#!/bin/sh
ctl=${WFM_STUB_CTL:?}
case "$*" in
    *awdl0*)
        st=$(/bin/cat "$ctl/awdl" 2>/dev/null || echo inactive)
        printf 'awdl0: flags=8843<UP,BROADCAST,RUNNING,SIMPLEX,MULTICAST> mtu 1500\n'
        printf '\toptions=6460<TSO4,TSO6,CHANNEL_IO,PARTIAL_CSUM,ZEROINVERT_CSUM>\n'
        printf '\tether 5e:aa:bb:cc:dd:ee\n'
        printf '\tinet6 fe80::5caa:bbff:fecc:ddee%%awdl0 prefixlen 64 scopeid 0xc\n'
        printf '\tnd6 options=201<PERFORMNUD,DAD>\n'
        printf '\tmedia: autoselect\n'
        printf '\tstatus: %s\n' "$st"
        ;;
esac
exit 0
EOF

cat >"$STUB/date" <<'EOF'
#!/bin/sh
ctl=${WFM_STUB_CTL:?}
for a in "$@"; do
    case "$a" in -r|-j|-f) exec /bin/date "$@" ;; esac
done
exec /bin/date -r "$(/bin/cat "$ctl/now")" "$@"
EOF

chmod +x "$STUB"/*

# ===================================================================== helpers
# 03:00 local today, so that a scenario (up to +7.5 h) stays on one date.
# Close to the real time, so mtime-based and name-based log cleanup agree (c).
NOW_BASE=$(/bin/date -j -f '%Y-%m-%d %H:%M:%S' "$(/bin/date +%Y-%m-%d) 03:00:00" +%s)
NOW=$NOW_BASE

set_now() { NOW=$1; echo "$1" >"$CTL/now"; }
set_mode() { echo "$1" >"$CTL/speed_mode"; }
set_boot() { echo "$1" >"$CTL/boottime"; }
set_k() { echo "$1" >"$CTL/netstat_k"; }
set_wifi_in() { echo "$1" >"$CTL/wifi_in_d"; }    # Wi-Fi bytes_in during the measurement (< 0: counter reset)
set_no_wifi() { echo "$1" >"$CTL/no_wifi"; }      # 1: no Wi-Fi rows; after/before: none after/before the measurement
local_date() { /bin/date -r "$NOW" "$@"; }

set_now "$NOW_BASE"
set_mode fast
set_boot "$BOOT1"
set_k 0
set_wifi_in "$D_WIFI_IN"
set_no_wifi 0
echo 1 >"$CTL/transmission"
echo inactive >"$CTL/awdl"
echo "$WEBHOOK_URL" >"$CTL/webhook_url"

# scenario settings; "-" leaves the variable unset (implementation default)
S_STATE="-"
S_WEBHOOK="-"
S_MIN="-"
# directory where the log is expected
S_LOGDIR=""

scenario() { # scenario <name> <state|-> <webhook|-> <min|->
    echo ""
    echo "--- $1 ---"
    S_STATE=$2
    S_WEBHOOK=$3
    S_MIN=$4
    if [ "$S_STATE" = "-" ]; then
        S_LOGDIR="$HOME/.local/state/wifi-monitor"
    else
        S_LOGDIR=$S_STATE
    fi
    rm -f "$CTL/discord_calls" "$CTL"/discord.*
    set_mode fast
    set_boot "$BOOT1"
    set_k 0
    set_wifi_in "$D_WIFI_IN"
    set_no_wifi 0
    echo 1 >"$CTL/transmission"
    echo inactive >"$CTL/awdl"
}

RUN_RC=0
run_monitor() {
    rm -f "$CTL/measured"
    RUN_RC=0
    (
        unset WIFI_MONITOR_STATE_DIR WIFI_MONITOR_WEBHOOK_ENV WIFI_MONITOR_MIN_MBPS
        if [ "$S_STATE" != "-" ]; then export WIFI_MONITOR_STATE_DIR="$S_STATE"; fi
        if [ "$S_WEBHOOK" != "-" ]; then export WIFI_MONITOR_WEBHOOK_ENV="$S_WEBHOOK"; fi
        if [ "$S_MIN" != "-" ]; then export WIFI_MONITOR_MIN_MBPS="$S_MIN"; fi
        exec "$IMPL"
    ) >"$RUNLOG" 2>&1 || RUN_RC=$?
}

# step <label> <mode> <seconds after NOW_BASE>: one run; a non-zero exit is a failure
step() {
    set_mode "$2"
    set_now $((NOW_BASE + $3))
    run_monitor
    if [ "$RUN_RC" -ne 0 ]; then
        fail "$1: wifi-monitor exited $RUN_RC"
        sed 's/^/    | /' "$RUNLOG" | head -n 20
    fi
}

log_file() { echo "$S_LOGDIR/$(local_date +%Y-%m-%d).jsonl"; }

last_line() {
    _f=$(log_file)
    if [ -f "$_f" ]; then tail -n 1 "$_f"; fi
}

line_count() {
    _f=$(log_file)
    if [ -f "$_f" ]; then wc -l <"$_f" | tr -d ' '; else echo 0; fi
}

discord_count() {
    if [ -f "$CTL/discord_calls" ]; then wc -l <"$CTL/discord_calls" | tr -d ' '; else echo 0; fi
}

# jqt <json> <jq args...>: true if the filter yields true
jqt() {
    _j=$1
    shift
    [ -n "$_j" ] || return 1
    printf '%s\n' "$_j" | "$JQ" -e "$@" >/dev/null 2>&1
}

F_NUM='def num: if type=="number" then . elif type=="string" then (tonumber? // null) else null end;'
F_ABS='def absd: if . < 0 then -. else . end;'

has_num() { # <json> <number>
    jqt "$1" --argjson v "$2" "$F_NUM any(..; num as \$n | \$n != null and \$n == \$v)"
}

has_approx() { # <json> <number> <tolerance>
    jqt "$1" --argjson v "$2" --argjson t "$3" \
        "$F_NUM $F_ABS any(..; num as \$n | \$n != null and ((\$n - \$v) | absd) <= \$t)"
}

has_text() { # <json> <text>: a string leaf contains it (case-insensitive), or a number equals it
    jqt "$1" --arg s "$2" \
        'any(..; (type=="string" and (ascii_downcase | contains($s | ascii_downcase))) or (type=="number" and tostring == $s))'
}

has_exact() { # <json> <text>: a string leaf equals it (case-insensitive) or a number prints as it
    jqt "$1" --arg s "$2" \
        'any(..; (type=="string" and ascii_downcase == ($s | ascii_downcase)) or (type=="number" and tostring == $s))'
}

F_MBPS='[paths(scalars) as $p | select($p | map(tostring) | join(".") | test("mbps"; "i")) | getpath($p)]'

mbps_approx() { # <json> <number>
    jqt "$1" --argjson v "$2" \
        "$F_NUM $F_ABS $F_MBPS | any(.[]; num as \$n | \$n != null and ((\$n - \$v) | absd) <= 0.05)"
}

wifi_rx_approx() { # <json> <number>: .speed.wifi_rx_mbps is a number within 0.05
    jqt "$1" --argjson v "$2" \
        '.speed.wifi_rx_mbps | if type == "number" then ((. - $v) | if . < 0 then -. else . end) <= 0.05 else false end'
}

wifi_rx_null() { # <json>: .speed has wifi_rx_mbps and it is null
    jqt "$1" '(.speed | type) == "object" and (.speed | has("wifi_rx_mbps")) and .speed.wifi_rx_mbps == null'
}

mbps_not_zero() { # <json>: no mbps value is 0
    jqt "$1" "$F_NUM $F_MBPS | all(.[]; num != 0)"
}

failure_marked() { # <json>: something in the record says the measurement failed
    jqt "$1" '[paths(scalars) as $p | {k: ($p | map(tostring) | join(".") | ascii_downcase), v: getpath($p)}]
        | any(.[]; .v == false or .v == "000" or .v == 28 or .v == "28"
            or ((.v | type) == "string" and (.v | test("fail|error|timeout|timed out"; "i")))
            or ((.k | test("http|code")) and (.v == 0 or .v == null)))'
}

absent_ci() { # <text> <needle>: case-insensitive substring is absent
    ! printf '%s\n' "$1" | grep -qiF -- "$2"
}

absent_re() { # <text> <ERE>
    ! printf '%s\n' "$1" | grep -qiE -- "$2"
}

pos() { # <text> <needle>: offset of the first occurrence
    _pre=${1%%"$2"*}
    echo "${#_pre}"
}

payload_has() { # <word>: last Discord payload contains it (raw or JSON \u escaped)
    [ -f "$CTL/discord.last" ] || return 1
    grep -qF -- "$1" "$CTL/discord.last"
}

# payload_has_num <ERE of a number>: last Discord payload shows that number on
# its own, not as part of another number (e.g. 125 must not match 195312500,
# 3.2 must not match 3.27901184). A trailing "." is allowed only when no digit follows.
payload_has_num() {
    [ -f "$CTL/discord.last" ] || return 1
    grep -qE -- "(^|[^0-9.])$1([^0-9.]|\\.([^0-9]|\$)|\$)" "$CTL/discord.last"
}

payload_has_word() { # <word> <\u escaped form>
    [ -f "$CTL/discord.last" ] || return 1
    grep -qF -- "$1" "$CTL/discord.last" || grep -qiF -- "$2" "$CTL/discord.last"
}

payload_lacks() { # <text>
    [ -f "$CTL/discord.last" ] || return 0
    ! grep -qiF -- "$1" "$CTL/discord.last"
}

speed_call_has_m30() { # some curl call to Cloudflare has "-m 30" / "--max-time 30"
    for _f in "$CTL"/curl.*; do
        [ -f "$_f" ] || continue
        grep -q 'speed.cloudflare.com' "$_f" || continue
        if awk '(p == "-m" || p == "--max-time") && $0 == "30" { f = 1 }
                $0 == "-m30" || $0 == "--max-time=30" { f = 1 }
                { p = $0 } END { exit !f }' "$_f"; then
            return 0
        fi
    done
    return 1
}

count_is() { # <label> <expected>
    _c=$(discord_count)
    if [ "$_c" = "$2" ]; then pass "$1"; else fail "$1 (Discord calls: $_c, expected $2)"; fi
}

echo "Work dir: $WORK"
echo "Impl:     $IMPL"
if [ ! -f "$IMPL" ]; then
    echo "(wifi-monitor is not there yet; the tests below are expected to fail)"
fi

check "wifi-monitor exists and is executable" test -x "$IMPL"

# ============================================== (a) one JSON line, all items
scenario "(a) JSON record: valid, all items, no SSID/BSSID/IP/MAC" "$WORK/st-a" "$WORK/no-webhook.env" -
step "a1" fast 0
check "a: exit status 0" test "$RUN_RC" -eq 0
L=$(last_line)
check "a: log file is <state>/YYYY-MM-DD.jsonl (local date)" test -f "$(log_file)"
check "a: exactly one line written" test "$(line_count)" = 1
check "a: line is a JSON object" jqt "$L" 'type == "object"'
check "a: time is local ISO 8601 ($(local_date +%Y-%m-%dT%H:%M)...)" \
    jqt "$L" --arg p "$(local_date +%Y-%m-%dT%H:%M)" \
    'any(..; type=="string" and startswith($p) and test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}"))'
check "a: boot time sec ($BOOT1)" has_num "$L" "$BOOT1"
check "a: Wi-Fi interface from networksetup (en7, not en1)" has_exact "$L" en7
check "a: HTTP code 200" has_num "$L" 200
check "a: received bytes 5000000" has_num "$L" 5000000
check "a: seconds 0.25" has_approx "$L" 0.25 0.0005
check "a: Mbps 160 under a key containing 'mbps'" mbps_approx "$L" 160
check "a: speed.wifi_rx_mbps = Wi-Fi rx $D_WIFI_IN B * 8 / 0.25 s = 163.95" wifi_rx_approx "$L" 163.950592
check "a: Wi-Fi rx diff during measurement ($D_WIFI_IN)" has_num "$L" "$D_WIFI_IN"
check "a: Wi-Fi tx diff during measurement ($D_WIFI_OUT)" has_num "$L" "$D_WIFI_OUT"
check "a: lo0 diff during measurement ($D_LO)" has_num "$L" "$D_LO"
check "a: utun* rx total during measurement ($D_UTUN_IN)" has_num "$L" "$D_UTUN_IN"
check "a: utun* tx total during measurement ($D_UTUN_OUT)" has_num "$L" "$D_UTUN_OUT"
check "a: en1 counters are not used as Wi-Fi ($D_EN1_IN absent)" eval '! has_num "$L" "$D_EN1_IN"'
check "a: Wi-Fi rows not double counted ($((D_WIFI_IN * 2)) absent)" eval '! has_num "$L" "$((D_WIFI_IN * 2))"'
check "a: utun rows not double counted ($((D_UTUN_IN * 2)) absent)" eval '! has_num "$L" "$((D_UTUN_IN * 2))"'
for P in BigSyncer Transmission "Chrome Helper" tailscaled SafariX; do
    check "a: top-5 process '$P' (2nd nettop sample)" has_text "$L" "$P"
done
check "a: 6th process (SixthProc, 99999) not in top 5" absent_ci "$L" SixthProc
check "a: first-sample-only process not used" absent_ci "$L" FirstSampleOnly
check "a: mDNSResponder (0 in 2nd sample) not in top 5" absent_ci "$L" mDNSResponder
check "a: process rx bytes from 2nd sample (9000000)" has_num "$L" 9000000
check "a: process tx bytes from 2nd sample (45000)" has_num "$L" 45000
check "a: cumulative 1st-sample bytes not used (40583482415 absent)" eval '! has_num "$L" 40583482415'
check "a: processes ordered by rx, numerically (BigSyncer < Chrome Helper < tailscaled < SafariX)" \
    eval '[ "$(pos "$L" BigSyncer)" -lt "$(pos "$L" "Chrome Helper")" ] && [ "$(pos "$L" "Chrome Helper")" -lt "$(pos "$L" tailscaled)" ] && [ "$(pos "$L" tailscaled)" -lt "$(pos "$L" SafariX)" ]'
check "a: nettop was run with -P -d -L 2 -s 5 -J bytes_in,bytes_out -x" \
    grep -q -- '-P -d -L 2 -s 5 -J bytes_in,bytes_out -x' "$CTL/nettop_args"
check "a: PHY Mode 802.11ax (current network)" has_text "$L" 802.11ax
check "a: Channel 149" has_text "$L" 149
check "a: Signal -58" has_text "$L" -58
check "a: Noise -93" has_text "$L" -93
check "a: Transmit Rate 864" has_text "$L" 864
check "a: MCS Index 9" has_exact "$L" 9
check "a: neighbor network values not used (802.11n, -80)" \
    eval '! has_exact "$L" 802.11n && absent_ci "$L" -80'
check "a: AWDL status inactive" has_text "$L" inactive
check "a: speed test URL is the 5MB Cloudflare one" \
    grep -qxF 'https://speed.cloudflare.com/__down?bytes=5000000' "$CTL/speed_urls"
check "a: speed test curl called with -m 30" speed_call_has_m30
for S in "$SSID" "$NEIGHBOR_SSID" "$BSSID" "$NEIGHBOR_BSSID" "$WIFI_MAC" "$EN0_MAC" "$EN1_MAC" "$AWDL_MAC" "$WIFI_IP" "$ROUTER_IP" "$TS_IP" "fe80:"; do
    check "a: no '$S' in the record" absent_ci "$L" "$S"
done
check "a: no MAC-address-like value" absent_re "$L" '([0-9a-f]{2}:){5}[0-9a-f]{2}'
check "a: no IPv4-address-like value" absent_re "$L" '(^|[^0-9.])([0-9]{1,3}\.){3}[0-9]{1,3}([^0-9.]|$)'
check "a: no Discord call without webhook.env" test "$(discord_count)" = 0

# Transmission running / not running, AWDL active
TR_ON=$("$JQ" -c '[paths(scalars) as $p | select($p | map(tostring) | join(".") | test("transmission"; "i")) | [$p, getpath($p)]]' <<EOF 2>/dev/null || true
$L
EOF
)
echo 0 >"$CTL/transmission"
echo active >"$CTL/awdl"
step "a2" fast 60
L2=$(last_line)
TR_OFF=$("$JQ" -c '[paths(scalars) as $p | select($p | map(tostring) | join(".") | test("transmission"; "i")) | [$p, getpath($p)]]' <<EOF 2>/dev/null || true
$L2
EOF
)
check "a: second run appends a second line" test "$(line_count)" = 2
check "a: Transmission state recorded under a key containing 'transmission'" \
    eval '[ -n "$TR_ON" ] && [ "$TR_ON" != "[]" ]'
check "a: Transmission state differs between running and not running" \
    eval '[ -n "$TR_ON" ] && [ "$TR_ON" != "$TR_OFF" ]'
check "a: AWDL status active" eval 'has_text "$L2" active && ! has_text "$L2" inactive'

# ======================================= (b) previous-run diff, boot time change
scenario "(b) diff since previous run; null when boot time changes" "$WORK/st-b" "$WORK/no-webhook.env" -
set_k 0
step "b1" fast 0
set_k "$K_STEP"
step "b2" fast 900
LB2=$(last_line)
PREV_PATHS=$(printf '%s\n' "$LB2" | "$JQ" -c --argjson a "$K_STEP" --argjson b "$((K_STEP - D_WIFI_IN))" \
    '[paths(numbers) as $p | select(getpath($p) == $a or getpath($p) == $b) | $p]' 2>/dev/null || true)
check "b: same boot -> Wi-Fi rx since previous run is $K_STEP (or $((K_STEP - D_WIFI_IN)))" \
    eval '[ -n "$PREV_PATHS" ] && [ "$PREV_PATHS" != "[]" ]'
set_boot "$BOOT2"
set_k 0
step "b3" fast 1800
LB3=$(last_line)
check "b: boot time changed -> new boot sec recorded ($BOOT2)" has_num "$LB3" "$BOOT2"
check "b: boot time changed -> diff since previous run is null" \
    jqt "$LB3" --argjson ps "${PREV_PATHS:-[]}" \
    '. as $r | ($ps | length) > 0 and ($ps | all(.[]; . as $p | (try ($r | getpath($p)) catch null) == null))'
check "b: boot time changed -> no diff computed across the reboot (no $((0 - K_STEP)) etc.)" \
    eval '! has_num "$LB3" "$((0 - K_STEP))" && ! has_num "$LB3" "$((0 - K_STEP - D_WIFI_IN))" && ! has_num "$LB3" "$((D_WIFI_IN - K_STEP))"'
check "b: boot time changed -> measurement diff still recorded ($D_WIFI_IN)" has_num "$LB3" "$D_WIFI_IN"
set_k "$K_STEP"
step "b4" fast 2700
LB4=$(last_line)
check "b: next run after reboot -> diff since previous run is a number again" \
    jqt "$LB4" --argjson ps "${PREV_PATHS:-[]}" \
    '. as $r | ($ps | length) > 0 and ($ps | all(.[]; . as $p | ((try ($r | getpath($p)) catch null) | type) == "number"))'

# ============================================= (c) old logs older than 31 days
scenario "(c) logs older than 31 days are removed" "$WORK/st-c" "$WORK/no-webhook.env" -
mkdir -p "$WORK/st-c"
for D in 40 33 29 1; do
    _t=$((NOW_BASE - D * 86400))
    _f="$WORK/st-c/$(/bin/date -r "$_t" +%Y-%m-%d).jsonl"
    echo '{"old":true}' >"$_f"
    touch -t "$(/bin/date -r "$_t" +%Y%m%d%H%M)" "$_f"
done
step "c1" fast 0
for D in 40 33; do
    _f="$WORK/st-c/$(/bin/date -r $((NOW_BASE - D * 86400)) +%Y-%m-%d).jsonl"
    check "c: $D-day-old log removed" test ! -e "$_f"
done
for D in 29 1; do
    _f="$WORK/st-c/$(/bin/date -r $((NOW_BASE - D * 86400)) +%Y-%m-%d).jsonl"
    check "c: $D-day-old log kept" test -f "$_f"
done
check "c: today's log written" test -f "$(log_file)"

# ============================================ (d) low / recovery notifications
WH="$WORK/webhook.env"
echo "DISCORD_WEBHOOK_URL=$WEBHOOK_URL" >"$WH"

# Wi-Fi rx 21406250 B: slow (12.5 s) -> 13.7 Mbps (< 20), fast (0.25 s) -> 685 Mbps
scenario "(d) low twice -> one notification; 6h suppression; recovery once" "$WORK/st-d" "$WH" -
set_wifi_in 21406250
step "d1" slow 0
count_is "d: first low (Wi-Fi rx 13.7 Mbps) -> no notification" 0
check "d: low record has curl Mbps 3.2" mbps_approx "$(last_line)" 3.2
check "d: low record has speed.wifi_rx_mbps 13.7" wifi_rx_approx "$(last_line)" 13.7
step "d2" slow 900
count_is "d: second low in a row -> one notification" 1
check "d: notification says low (低下)" payload_has_word "低下" '低下'
check "d: notification uses Discord embeds" payload_has embeds
check "d: notification has the curl speed (3.2)" payload_has_num '3\.20*'
check "d: notification has the Wi-Fi rx total speed (13.7)" payload_has_num '13\.70*'
check "d: notification has the Wi-Fi interface (en7)" payload_has en7
check "d: notification has lo0" payload_has lo0
check "d: notification has Transmit Rate (864)" payload_has 864
check "d: notification has MCS (9)" eval 'payload_has MCS && payload_has 9'
check "d: notification has top-3 processes" \
    eval 'payload_has BigSyncer && payload_has Transmission && payload_has "Chrome Helper"'
check "d: notification has only top 3 (no 4th: tailscaled)" payload_lacks tailscaled
check "d: notification has runbook path" payload_has runbooks/imac-wifi-slow.md
check "d: notification has no old docs/ runbook path" payload_lacks docs/runbooks/
for S in "$SSID" "$BSSID" "$WIFI_MAC" "$WIFI_IP"; do
    check "d: no '$S' in the notification" payload_lacks "$S"
done
step "d3" slow 1800
count_is "d: still low 30 min later -> no new notification" 1
step "d4" slow 18000
count_is "d: still low 5 h later -> no new notification" 1
step "d5" slow 23400
count_is "d: still low 6.5 h after the notification -> notified again" 2
step "d6" fast 24300
count_is "d: back above threshold -> one recovery notification" 3
check "d: notification says recovery (回復)" payload_has_word "回復" '回復'
step "d7" fast 25200
count_is "d: still fine -> no second recovery" 3
step "d8" slow 26100
count_is "d: one low after recovery -> no notification" 3
step "d9" fast 27000
count_is "d: fine after a single low -> no recovery notification" 3

scenario "(e) lows not in a row -> no notification" "$WORK/st-e" "$WH" -
step "e1" slow 0
step "e2" fast 900
step "e3" slow 1800
count_is "e: low, fine, low -> no notification" 0
step "e4" fast 2700
count_is "e: fine after the single low -> no recovery" 0

# Wi-Fi rx is large (195312500 B); a failed measurement is low anyway.
scenario "(f) measurement failure twice -> low notification (even with high Wi-Fi rx)" "$WORK/st-f" "$WH" -
set_wifi_in 195312500
step "f1" fail 0
LF=$(last_line)
check "f: failure is recorded (a line is written)" test "$(line_count)" = 1
check "f: failure is not recorded as 0 Mbps" mbps_not_zero "$LF"
check "f: record shows the failure (exit/HTTP code/error)" failure_marked "$LF"
count_is "f: first failure -> no notification" 0
step "f2" fail 900
count_is "f: second failure in a row -> one notification" 1
check "f: notification says low (低下)" payload_has_word "低下" '低下'
step "f3" fast 1800
count_is "f: success after failures -> recovery notification" 2

scenario "(g) WIFI_MONITOR_MIN_MBPS=200: Wi-Fi rx 163.95 Mbps counts as low" "$WORK/st-g" "$WH" 200
step "g1" fast 0
step "g2" fast 900
count_is "g: Wi-Fi rx 163.95 < 200 twice -> one notification" 1

# Wi-Fi rx 5000000 B / 0.25 s -> exactly 160 Mbps
scenario "(h) WIFI_MONITOR_MIN_MBPS=160: Wi-Fi rx 160 Mbps is not low (strictly below)" "$WORK/st-h" "$WH" 160
set_wifi_in 5000000
step "h1" fast 0
check "h: speed.wifi_rx_mbps is 160" wifi_rx_approx "$(last_line)" 160
step "h2" fast 900
count_is "h: Wi-Fi rx 160 == threshold twice -> no notification" 0

scenario "(i) webhook.env missing -> record only, exit 0" "$WORK/st-i" "$WORK/missing/webhook.env" -
step "i1" slow 0
check "i: exit 0 (1st low)" test "$RUN_RC" -eq 0
step "i2" slow 900
check "i: exit 0 (2nd low)" test "$RUN_RC" -eq 0
check "i: both runs recorded" test "$(line_count)" = 2
count_is "i: no Discord call" 0

EMPTY_WH="$WORK/empty-webhook.env"
echo "DISCORD_WEBHOOK_URL=" >"$EMPTY_WH"
scenario "(j) DISCORD_WEBHOOK_URL empty -> record only, exit 0" "$WORK/st-j" "$EMPTY_WH" -
step "j1" slow 0
check "j: exit 0 (1st low)" test "$RUN_RC" -eq 0
step "j2" slow 900
check "j: exit 0 (2nd low)" test "$RUN_RC" -eq 0
check "j: both runs recorded" test "$(line_count)" = 2
count_is "j: no Discord call" 0

scenario "(k) defaults: no env vars, HOME without webhook.env" - - -
step "k1" slow 0
check "k: exit 0" test "$RUN_RC" -eq 0
check "k: log under \$HOME/.local/state/wifi-monitor" test -f "$(log_file)"
step "k2" slow 900
count_is "k: no webhook.env in HOME -> no Discord call" 0

scenario "(l) defaults: \$HOME/.config/tailscale-monitor/webhook.env, threshold 20" - - -
mkdir -p "$HOME/.config/tailscale-monitor"
echo "DISCORD_WEBHOOK_URL=$WEBHOOK_URL" >"$HOME/.config/tailscale-monitor/webhook.env"
rm -rf "$HOME/.local/state/wifi-monitor"
step "l1" fast 0
step "l2" fast 900
count_is "l: 160 Mbps >= default 20 -> no notification" 0
step "l3" slow 1800
step "l4" slow 2700
count_is "l: 3.2 Mbps < default 20 twice -> notification via default webhook.env" 1
rm -f "$HOME/.config/tailscale-monitor/webhook.env"

# ============================ (m) curl slow, Wi-Fi rx total high -> not low
# Wi-Fi rx 195312500 B / 12.5 s -> 125 Mbps (2026-12-28 23:57 case: curl low
# because Transmission receives a lot, Wi-Fi itself fine).
scenario "(m) only curl is slow (Wi-Fi rx 125 Mbps) -> no low notification" "$WORK/st-m" "$WH" -
set_wifi_in 195312500
step "m1" slow 0
LM=$(last_line)
check "m: record has curl Mbps 3.2" mbps_approx "$LM" 3.2
check "m: record has speed.wifi_rx_mbps 125" wifi_rx_approx "$LM" 125
step "m2" slow 900
count_is "m: curl 3.2 Mbps twice, Wi-Fi rx 125 Mbps -> no notification" 0
step "m3" slow 1800
count_is "m: curl 3.2 Mbps three times, Wi-Fi rx 125 Mbps -> no notification" 0
set_wifi_in "$D_WIFI_IN"
step "m4" slow 2700
step "m5" slow 3600
count_is "m: then Wi-Fi rx 3.28 Mbps twice -> one low notification" 1
set_wifi_in 195312500
step "m6" slow 4500
count_is "m: curl still 3.2 Mbps but Wi-Fi rx back to 125 Mbps -> recovery" 2
check "m: notification says recovery (回復)" payload_has_word "回復" '回復'
check "m: recovery notification has the curl speed (3.2)" payload_has_num '3\.20*'
# 125 alone (or 125.0...), not the 125 inside the en7 rx bytes 195312500
check "m: recovery notification has the Wi-Fi rx total speed (125)" payload_has_num '125(\.0+)?'

# ============================ (n) curl fast, Wi-Fi rx total low -> low
# Wi-Fi rx 312500 B / 0.25 s -> 10 Mbps (< 20) while curl shows 160 Mbps.
scenario "(n) curl 160 Mbps but Wi-Fi rx 10 Mbps -> low" "$WORK/st-n" "$WH" -
set_wifi_in 312500
step "n1" fast 0
check "n: record has speed.wifi_rx_mbps 10" wifi_rx_approx "$(last_line)" 10
count_is "n: first low -> no notification" 0
step "n2" fast 900
count_is "n: Wi-Fi rx 10 Mbps twice -> one low notification" 1
check "n: notification says low (低下)" payload_has_word "低下" '低下'
check "n: notification has the curl speed (160)" payload_has_num '160(\.0+)?'

# ============================ (o) Wi-Fi rx amount cannot be taken -> low
scenario "(o) no Wi-Fi rows in netstat -> wifi_rx_mbps null, counts as low" "$WORK/st-o" "$WH" -
set_no_wifi 1
step "o1" fast 0
check "o: a line is written" test "$(line_count)" = 1
check "o: speed.wifi_rx_mbps is null" wifi_rx_null "$(last_line)"
count_is "o: first low -> no notification" 0
step "o2" fast 900
count_is "o: twice without Wi-Fi rx (curl 160 Mbps) -> one low notification" 1
set_no_wifi 0
step "o3" fast 1800
count_is "o: Wi-Fi rx back (163.95 Mbps) -> recovery" 2

# ============================ (p) Wi-Fi counter reset during the measurement -> low
# After < before (delta -1000000): no Wi-Fi rx amount, so null and low even with curl 160 Mbps.
scenario "(p) Wi-Fi counter goes down during the measurement -> wifi_rx_mbps null, low" "$WORK/st-p" "$WH" -
set_wifi_in -1000000
step "p1" fast 0
LP=$(last_line)
check "p: a line is written" test "$(line_count)" = 1
check "p: speed.wifi_rx_mbps is null (not a negative speed)" wifi_rx_null "$LP"
count_is "p: first low -> no notification" 0
step "p2" fast 900
count_is "p: counter reset twice (curl 160 Mbps) -> one low notification" 1
check "p: notification says low (低下)" payload_has_word "低下" '低下'
set_wifi_in "$D_WIFI_IN"
step "p3" fast 1800
check "p: normal counters -> speed.wifi_rx_mbps 163.95 again" wifi_rx_approx "$(last_line)" 163.950592
count_is "p: Wi-Fi rx back -> recovery" 2

# ============================ (q) Wi-Fi rows disappear during the measurement -> low
scenario "(q) Wi-Fi rows gone after the measurement -> wifi_rx_mbps null, low" "$WORK/st-q" "$WH" -
set_no_wifi after
step "q1" fast 0
check "q: a line is written" test "$(line_count)" = 1
check "q: speed.wifi_rx_mbps is null" wifi_rx_null "$(last_line)"
count_is "q: first low -> no notification" 0
step "q2" fast 900
count_is "q: Wi-Fi rows gone twice (curl 160 Mbps) -> one low notification" 1
check "q: notification says low (低下)" payload_has_word "低下" '低下'
set_no_wifi 0
step "q3" fast 1800
count_is "q: Wi-Fi rows back -> recovery" 2

# Wi-Fi rows only appear after the measurement: no "before" value -> null, low
scenario "(r) Wi-Fi rows missing before the measurement -> wifi_rx_mbps null, low" "$WORK/st-r" "$WH" -
set_no_wifi before
step "r1" fast 0
check "r: speed.wifi_rx_mbps is null" wifi_rx_null "$(last_line)"
step "r2" fast 900
count_is "r: twice without a before value (curl 160 Mbps) -> one low notification" 1

# ====================================================== network / sandbox guard
echo ""
echo "--- (z) no other network access ---"
if [ -f "$CTL/unexpected" ]; then
    fail "z: curl called with an unexpected URL:"
    sed 's/^/    | /' "$CTL/unexpected"
else
    pass "z: curl only used for Cloudflare and the Discord webhook"
fi

echo ""
echo "=== $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ]
