# SPEC: iMac のログイン時に SSH 鍵を読み込み、Herdr の core を GUI のセッションで起動し直す

## 背景
iMac の herdr-core が MacBook からの SSH ログインで起動されると、Herdr の端末に SSH_AUTH_SOCK がなく、keychain も使えない（T007）。iMac のデスクトップで `ssh-add --apple-use-keychain` と `hc server restart --fresh` を実行すると解消するが、iMac の再起動の後は元に戻る。ログイン時にこれを自動で行う。対象は iMac（ホスト名 `iMac-2020`）だけ。

## 変更（触ってよいファイル）
- `home/bin/herdr-login`（新規、実行権限 755）
- `hosts/iMac-2020/Library/LaunchAgents/local.herdr-login.plist`（新規）
- `hosts/iMac-2020/CANDIDATES_HOST`（1 行追加）
- `home/tests/test_herdr_login.sh`（新規。テストの担当だけが書く）
- `home/Makefile` の `test` の対象に 1 行追加（`@if [ -f ./tests/test_herdr_login.sh ]; then sh ./tests/test_herdr_login.sh; fi`）

## `home/bin/herdr-login` のふるまい
POSIX sh、先頭は `#!/bin/sh` と `set -eu`。

1. 次の環境変数で、呼び出すコマンドを差し替えられる（テスト用）。既定値は右。
   - `HERDR_LOGIN_HC` = `$HOME/.local/bin/hc`
   - `HERDR_LOGIN_SSH_ADD` = `/usr/bin/ssh-add`
2. 1 行ずつ、標準出力にログを書く。各行の先頭は `date '+%Y-%m-%dT%H:%M:%S%z'` の時刻と空白。
3. `SSH_AUTH_SOCK` が空か未設定なら、`ssh_auth_sock=missing` をログに書き、hc を呼ばずに終了コード 2 で終わる。設定されていれば `ssh_auth_sock=set` を書く（値そのものは書かない）。
4. `"$HERDR_LOGIN_SSH_ADD" --apple-load-keychain` を実行する。成功なら `ssh_add=ok`、失敗なら `ssh_add=failed rc=<終了コード>` を書き、処理を続ける（失敗で止まらない）。ssh-add の標準出力と標準エラーはログに入れない（鍵のコメントにメールアドレスが入るため）。
5. `"$HERDR_LOGIN_HC" server restart --fresh` を実行する。成功なら `hc=restart ok` を書いて終了コード 0。
6. 5 が失敗したら `hc=restart failed rc=<終了コード>` を書き、`"$HERDR_LOGIN_HC" server start` を実行する。成功なら `hc=start ok` で終了コード 0、失敗なら `hc=start failed rc=<終了コード>` で終了コード 1。
7. hc の標準出力と標準エラーは、そのままログ（標準出力・標準エラー）に流してよい。
8. ネットワークに接続しない。上のコマンド以外を実行しない（`date` は除く）。

## `local.herdr-login.plist`
- `Label`: `local.herdr-login`
- `ProgramArguments`: `/Users/hu/bin/herdr-login` だけ
- `RunAtLoad`: true。`StartInterval` と `KeepAlive` は置かない。
- `LimitLoadToSessionType`: `Aqua`（GUI のログインのセッションだけで動く）
- `StandardOutPath`: `/Users/hu/.local/state/herdr-login/stdout.log`、`StandardErrorPath`: `/Users/hu/.local/state/herdr-login/stderr.log`
- `EnvironmentVariables` の `PATH`: `/Users/hu/.local/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin`
- `ProcessType`: `Interactive`
- 既存の `local.wifi-monitor.plist` と同じ書式（タブのインデント、XML の宣言と DOCTYPE）。

## 受入条件
- A1: `plutil -lint hosts/iMac-2020/Library/LaunchAgents/local.herdr-login.plist` が OK。上の各キーの値が仕様どおり。
- A2: `hosts/iMac-2020/CANDIDATES_HOST` に `Library/LaunchAgents/local.herdr-login.plist` の行がある。ほかのホストのファイルは変えない。
- A3: `home/tests/test_herdr_login.sh` が、hc と ssh-add を差し替えた状態で、ふるまいの 3〜6 の各分岐（SSH_AUTH_SOCK なし、ssh-add の失敗で続行、restart 成功、restart 失敗から start 成功、両方失敗）の終了コードとログの行を確かめ、すべて成功する。ssh-add の出力がログに出ないことも確かめる。
- A4: `make test` がすべて成功する。
- A5: `sh -n home/bin/herdr-login` が成功し、実行権限がある。
- A6（Chief が iMac で確かめる。人間の承認の後）: `make deploy` の後、`launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/local.herdr-login.plist` で読み込むと、ログに `ssh_auth_sock=set` と `hc=restart ok` が出る。その後に開いた新しい Herdr の端末で SSH_AUTH_SOCK があり、`ssh -o BatchMode=yes -T git@github.com` が成功する。既存の端末は残る。
- A7（人間が iMac を再起動したときに確かめる）: 再起動・ログインの後、A6 と同じ結果になる。

## 制約・既知の点
- 再起動の後、GUI へのログインより先に MacBook からの接続が core を起動しても、ログイン時に `restart --fresh` で GUI の環境に入れ替わる。ただし、それより前に開いた端末は SSH の環境のまま。
- 鍵のパスフレーズは keychain に保存済み（人間が 2026-12-31 に `ssh-add --apple-use-keychain` を実行）。
- `home/bin/` は全ホストに配置されるが、LaunchAgent は iMac だけに置くので、ほかのホストでは動かない。
