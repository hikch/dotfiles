# iMac の Wi-Fi が遅くなったとき

導入時、`launchctl load` の前に `mkdir -p ~/.local/state/wifi-monitor` を実行する（launchd はログのフォルダを作らないため）。

状態を壊す操作（Wi-Fi の入れ直し、Transmission の停止、tailscale の再起動）の前に、1〜4 を済ませる。診断データは機密情報を含む可能性があるため、dotfiles の外に保存する。

1. 時刻と、直前の出来事（Transmission の状態、定期ジョブ、スリープ復帰など）をメモする。`~/.local/state/wifi-monitor/` の当日のログを保存する。

   ```sh
   capture_dir="$HOME/wifi-diagnosis/$(date +%Y%m%d-%H%M%S)"
   mkdir -p "$capture_dir"
   date '+%Y-%m-%dT%H:%M:%S%z' > "$capture_dir/notes.txt"
   cp "$HOME/.local/state/wifi-monitor/$(date +%Y-%m-%d).jsonl" "$capture_dir/"
   # notes.txt に直前の出来事を追記する。
   ```

2. 同じ時間の範囲で、次をまとめて取る: `netstat -ib`（前）→ 60 秒の curl（25MB）→ `netstat -ib`（後）。同時に `sudo netstat -s -p tcp`（前と後）と `nettop` の差分。

   ```sh
   # 手順5・6でもこの一組を繰り返す。毎回別の保存先を作る。
   measurement_dir="$capture_dir/$(date +%Y%m%d-%H%M%S)"
   mkdir -p "$measurement_dir"
   sudo -v
   netstat -ib > "$measurement_dir/netstat-before.txt"
   sudo netstat -s -p tcp > "$measurement_dir/tcp-before.txt"
   nettop -P -d -L 2 -s 60 -J bytes_in,bytes_out -x > "$measurement_dir/nettop.csv" &
   nettop_pid=$!
   curl -m 60 -o /dev/null \
     -w 'HTTP=%{http_code} bytes=%{size_download} seconds=%{time_total}\n' \
     'https://speed.cloudflare.com/__down?bytes=25000000' \
     > "$measurement_dir/curl.txt" 2> "$measurement_dir/curl-error.txt"
   netstat -ib > "$measurement_dir/netstat-after.txt"
   sudo netstat -s -p tcp > "$measurement_dir/tcp-after.txt"
   wait "$nettop_pid"
   ```

   curl は最大60秒で終了する。25MB の受信が終われば先に終了するため、実際の測定秒数も残す。nettop は2回目の差分を確認する。

3. MacBook で、iMac に送られている電波の速度を確かめる（ワイヤレス診断のスニファ等。可能な場合）。MacBook で Option キーを押しながら Wi-Fi メニューを開き「ワイヤレス診断を開く」→「ウインドウ」→「スニファ」で該当チャネルを選び、同時刻の記録を dotfiles の外に保存する。

4. `sudo wdutil info` と `sudo wdutil diagnose`（出力は dotfiles の外へ）。

   ```sh
   sudo wdutil info > "$capture_dir/wdutil-info.txt"
   sudo wdutil diagnose -f "$capture_dir"
   ```

5. 1 つずつ操作して、そのたびに 2 と同じ測定をする: 大量の通信が見つかればそれを止める → tailscale → Wi-Fi のオフ→オン。どの操作で回復したかを記録する。Transmission 等は該当アプリで停止し、tailscale はメニューバーで切断・再接続する。Wi-Fi の操作は次のとおり（リモート接続は切断される）。

   ```sh
   wifi_interface=$(networksetup -listallhardwareports | awk '
     /^Hardware Port:/ {wifi=($0 ~ /Wi-Fi|AirPort/)}
     wifi && /^Device:/ {print $2; exit}')
   networksetup -setairportpower "$wifi_interface" off
   networksetup -setairportpower "$wifi_interface" on
   # 操作時刻と結果を notes.txt に追記し、手順2を繰り返す。
   ```

6. 回復後に 2 と同じ測定をして、正常時の基準として残す。
