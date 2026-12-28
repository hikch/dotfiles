# SPEC: iMac の Wi-Fi 監視（再発時に原因を特定するため）

## 目的
iMac（iMac-2020）の Wi-Fi で、受信が約 3.6 Mbps に落ちて Wi-Fi の入れ直しで戻る不調が起きた（2026-12-15、12-28）。原因は未特定。次に再発したときに原因を特定できるよう、軽い監視を常に動かし、低下を Discord に通知する。

## 背景
- 診断の経緯: scratchpad の `research/imac-wifi-diagnosis.md`（Chief、Codex、Gemini の評価を含む）。要点:
  - 不調時は、インターネットからでも LAN の中でも、接続を 4 本にしても、受信の合計が約 3.6 Mbps で頭打ち。pf・dnctl の制限なし。IPv4/IPv6 の差なし。
  - macOS の `netstat -s -p tcp` は全インターフェースの合計で、ループバック（lo0、MTU 16384）を含む。不調時に 65 秒で 356MB を数えたが、同じ時間のインターフェースごとの流量を取っていなかったため、正体が分からなかった。
  - ping の跳ねは正常時にも MacBook にも出るので、異常の目印にならない。
  - 回復後の正常時の下りは 134〜158 Mbps。
- 人間の決定（2026-12-28）: 原因の特定を優先する（当面 Wi-Fi のまま）。低下を見つけたら通知する。
- 既存の手本: `home/bin/tailscale-healthcheck`、`hosts/iMac-2020/Library/LaunchAgents/local.tailscale-monitor.plist`、`home/.config/tailscale-monitor/`（Discord の Webhook。`webhook.env` は git の対象外）。

## 作るもの
1. `home/bin/wifi-monitor`（新規、POSIX sh、`set -eu`）。1 回の実行で次を行い、JSON 1 行を記録する。
   - 時刻（ローカルの ISO 8601）、起動時刻（`sysctl -n kern.boottime` の sec）。
   - Wi-Fi のインターフェース名を `networksetup -listallhardwareports` から求める（en1 と決め打ちしない）。
   - 速度の測定: `curl` で `https://speed.cloudflare.com/__down?bytes=5000000`（5MB、`-m 30`）。記録する値: HTTP コード、受信バイト数、秒数、Mbps。失敗は失敗として記録し、0 Mbps と区別する。
   - 測定の直前と直後の `netstat -ib` から、Wi-Fi のインターフェース、`lo0`、`utun*`（合計）の受信・送信バイトの差分。前回の実行からの差分も記録する（前回値は状態ファイルに保存。起動時刻が変わったら差分は null）。
   - 測定中のプロセスごとの通信量: `nettop -P -d -L 2 -s 5 -J bytes_in,bytes_out -x` の 2 回目の値から、受信の多い上位 5 プロセス（名前と受信・送信バイト）。速度の測定と並行して取る。
   - Wi-Fi の状態: `system_profiler SPAirPortDataType` の現在の接続から、PHY Mode、Channel、Signal/Noise、Transmit Rate、MCS Index。**SSID、BSSID、IP アドレス、MAC アドレスは記録しない。**
   - Transmission が動いているか（`pgrep -x Transmission` の有無）。
   - AWDL の状態（`ifconfig awdl0` の status）。
2. 記録先: `${WIFI_MONITOR_STATE_DIR:-$HOME/.local/state/wifi-monitor}/YYYY-MM-DD.jsonl`。31 日より古いファイルは実行のたびに消す。状態ファイルも同じディレクトリ。
3. 通知: `${WIFI_MONITOR_WEBHOOK_ENV:-$HOME/.config/tailscale-monitor/webhook.env}` の `DISCORD_WEBHOOK_URL` に送る（tailscale-healthcheck と同じ embed 形式）。
   - 「低い」の判定は、curl の速度ではなく、**測定中に Wi-Fi のインターフェースが受け取った合計の速度**（`during_measurement.wifi.bytes_in` × 8 ÷ curl の秒数、Mbps）で行う。これが `${WIFI_MONITOR_MIN_MBPS:-20}` Mbps 未満なら低い。理由: Transmission などが大量に受信していると、Wi-Fi が正常でも curl の速度は下がる（2026-12-28 23:57 の実測: curl 6.35 Mbps、同じ時間の Wi-Fi の受信は約 125 Mbps）。測定の失敗、または Wi-Fi の受信量が取れないときは低いとみなす。
   - 記録の JSON の `speed` に、この合計の速度を `wifi_rx_mbps` として加える（取れなければ null）。
   - 低い状態、または測定の失敗が **2 回続いたら** 「低下」を通知する。続いている間は 6 時間に 1 回まで。
   - 低下の通知のあと、しきい値以上に戻ったら「回復」を通知する。
   - 通知の本文: 速度（curl と Wi-Fi の受信の合計の両方）、Wi-Fi のインターフェースと lo0 の受信量、受信の多いプロセスの上位 3 つ、Transmit Rate、MCS、そして「再発時の手順: docs/runbooks/imac-wifi-slow.md」。
   - webhook.env がない、または未設定のときは、記録だけ行い、通知を飛ばす（エラー終了しない）。
4. `hosts/iMac-2020/Library/LaunchAgents/local.wifi-monitor.plist`（新規）: `local.tailscale-monitor.plist` と同じ形式で、`StartInterval` 900、`RunAtLoad` true、出力は `~/.local/state/wifi-monitor/{stdout,stderr}.log`、`ProcessType` Background、`Nice` 1。`ProgramArguments` は `home/bin/wifi-monitor` が deploy される実際のパス（既存の tailscale-monitor の plist の書き方に合わせる。合わせられない理由があれば報告する）。
5. `hosts/iMac-2020/CANDIDATES_HOST` に `Library/LaunchAgents/local.wifi-monitor.plist` を追加する。
6. `docs/runbooks/imac-wifi-slow.md`（新規）: 再発したときの手順。下の「再発時の手順」をそのまま、コマンド付きで書く。
7. 既存の `hosts/iMac-2020/Library/LaunchAgents/local.tailscale-monitor.plist` の `ProgramArguments` が `/Users/hu/dotfiles/bin/tailscale-healthcheck`（存在しないパス）になっていて、2026-03-11 から終了コード 78 で動いていない。新しい plist と同じく、deploy 先の `/Users/hu/bin/tailscale-healthcheck` に直す。他の行は変えない。
8. sudo は使わない。外部への送信は Cloudflare の速度測定と Discord の Webhook だけ。

## 再発時の手順（runbook の中身）
状態を壊す操作（Wi-Fi の入れ直し、Transmission の停止、tailscale の再起動）の前に、1〜4 を済ませる。
1. 時刻と、直前の出来事（Transmission の状態、定期ジョブ、スリープ復帰など）をメモする。`~/.local/state/wifi-monitor/` の当日のログを保存する。
2. 同じ時間の範囲で、次をまとめて取る: `netstat -ib`（前）→ 60 秒の curl（25MB）→ `netstat -ib`（後）。同時に `sudo netstat -s -p tcp`（前と後）と `nettop` の差分。
3. MacBook で、iMac に送られている電波の速度を確かめる（ワイヤレス診断のスニファ等。可能な場合）。
4. `sudo wdutil info` と `sudo wdutil diagnose`（出力は dotfiles の外へ）。
5. 1 つずつ操作して、そのたびに 2 と同じ測定をする: 大量の通信が見つかればそれを止める → tailscale → Wi-Fi のオフ→オン。どの操作で回復したかを記録する。
6. 回復後に 2 と同じ測定をして、正常時の基準として残す。

## インターフェース（テストと実装の共通の約束）
- `wifi-monitor` は、使うコマンド（`curl`、`netstat`、`nettop`、`networksetup`、`system_profiler`、`sysctl`、`pgrep`、`ifconfig`、`date`）を PATH から呼ぶ。テストは PATH の先頭にスタブを置いて差し替える。
- 環境変数: `WIFI_MONITOR_STATE_DIR`、`WIFI_MONITOR_WEBHOOK_ENV`、`WIFI_MONITOR_MIN_MBPS`。Discord への送信も `curl` を使い、スタブで捕まえられるようにする。
- テストは `home/tests/test_wifi_monitor.sh`（POSIX sh、`set -eu`、一時ディレクトリだけを使い、実 HOME・実ネットワークを使わない）。担当は tester。`home/Makefile` の `test` ターゲットから、ファイルがあれば実行する（既存の test_host_overlay.sh と同じ書き方）。

## 受入条件
1. 変更は上の「作るもの」のファイル（7 の tailscale-monitor の plist を含む）、`home/Makefile` の test ターゲット、テストファイルだけ。
2. JSON 1 行が有効な JSON で、上の項目をすべて含み、SSID・BSSID・IP・MAC を含まない。
3. Wi-Fi の受信の合計の速度が、しきい値未満の状態が 2 回続いたときだけ（curl の速度だけが低いときは通知しない）「低下」が 1 回通知され、6 時間以内の続きでは通知されない。戻ったら「回復」が 1 回通知される。webhook.env がなくても正常終了する。
4. 起動時刻が変わったとき、前回からの差分が null になる。31 日より古いログが消える。
5. `make test` が成功する。
6. iMac で deploy と `launchctl load` 後、15 分ごとに記録され、1 回の実行が 60 秒以内に終わる（Chief が確認）。
