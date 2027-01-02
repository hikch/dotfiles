# SPEC: Intel iMac 用の devbox global 設定（案 A）

## 目的
Intel iMac（iMac-2020, x86_64-darwin）で `devbox global install` を成功させ、シェル起動時の「Your devbox environment may be out of date」警告を消す。Apple Silicon の Mac の設定と動作は変えない。

## 背景
- devbox global の場所は `~/.local/share/devbox/global/default` 固定（host ごとの切り替え手段はない）。現在は PARTIAL_LINKS で `home/.local/share/devbox/global/default` を全 host に link し、devbox.json / devbox.lock を共有している。
- Nixpkgs 26.11 は x86_64-darwin をサポートしない。最後の対応版は 26.05（`github:NixOS/nixpkgs/nixpkgs-26.05-darwin`、保守は 2026 年末まで）。GitHub issue #6。
- 調査レポート: Researcher（2026-12-17）。

## 設計
1. iMac 用の devbox global ディレクトリを `hosts/iMac-2020/.local/share/devbox/global/default/` に置く（devbox.json、devbox.lock、devbox が作る `.devbox/` 用の `.gitignore` は既存の共有ディレクトリに合わせる）。
2. `hosts/iMac-2020/CANDIDATES_HOST` に `.local/share/devbox/global/default` を追加する。
3. `home/Makefile` の deploy で、**host overlay にある項目が PARTIAL_LINKS より優先される**ようにする。具体的には、PARTIAL_LINKS の各項目について、現在の host の `CANDIDATES_HOST` に同じパスがあれば、共有側の link を作らない（または host overlay を PARTIAL_LINKS の後に適用する）。どちらの方式にするかは実装者が選び、理由を報告する。Apple Silicon の host（`hosts/<host>/CANDIDATES_HOST` に該当項目がない host）の deploy 結果は変えない。
4. iMac 用 devbox.json のパッケージは、すべて `github:NixOS/nixpkgs/nixpkgs-26.05-darwin#<attr>` の flake 参照で指定する（配列形式で可）。対象は共有 devbox.json のうち次のもの:
   direnv, nix-direnv, fish, fzf, jq, ripgrep, tmux, tree, uv, gh, ffmpeg, pandoc, mercurial, openssl, mas, git-filter-repo, rclone, gitleaks, nodejs_22, google-cloud-sql-proxy, elmPackages.elm-language-server, playwright-mcp
   - 26.05 の x86_64-darwin に存在しない、または build できないものは外し、外したものと理由を報告する。
   - 次は iMac では Homebrew で入れているので含めない: claude-code, codex, antigravity-cli, github-copilot-cli, herdr。
5. 共有の `home/.local/share/devbox/global/default/` は変更しない。
6. iMac 用 devbox.json に `"nixpkgs": {"commit": "ec62a4a1d82c8354aa61aaa377d4d513e51e466f"}`（nixpkgs-26.05-darwin を 2026-12-17 に解決した rev）を加える。devbox はこの値をシェル環境の土台（stdenv）に使う。これがないと devbox 既定の 26.11 系が土台になり、`print-dev-env` が x86_64-darwin 非対応で失敗する（iMac で確認済み）。
7. devbox は `.devbox/state.json` の `is_fish` に「最後に install したシェルが fish か」を記録し、もう一方のシェルでは out of date 警告を出す（devbox の仕様。全 host 共通）。対処（人間が 2026-12-18 に案 1 を承認）:
   - 状態は fish（主シェル）に合わせる。ルート `Makefile` の `devbox-global-install` は、fish が使えるときは `SHELL` を fish のパスにして `devbox global install` を実行する（fish がない初回 init では従来どおり）。既存の `|| devbox global update` のフォールバックは変えない。
   - zsh 側（`home/.profile`）の `devbox global shellenv` に `-q` を付けて警告を出さない。fish 側（`home/.config/fish/config.fish`）の shellenv は変えない。
   - devbox は `$SHELL` で fish かどうかを判定する。`config.fish` 7 行目の `set -gx SHELL $(which fish)` は、ログイン直後の PATH に fish がないと空になり、fish でも警告が出る（MacBook で確認済み）。`set -gx SHELL (status fish-path)` に変える。
   - ルート `Makefile` で devbox global の状態を書き換えるすべての入口（`devbox-global-install`、`packages/update`、`devbox/cleanup`）は、同じ方法（fish があれば `SHELL` を fish のパスにする）で devbox を実行する。方法は 1 か所にまとめ、3 か所から使う（レビュー指摘、2026-12-18）。
8. `home/Makefile` の `deploy/dry-run` が表示する PARTIAL_LINKS は、deploy と同じく host overlay の項目を除いたもの（`SHARED_PARTIAL_LINKS`）にする（レビュー指摘、2026-12-18）。

## インターフェース（テストと実装の共通の約束）
- `home/Makefile` の deploy は、make 変数 `HOST`（既定 `$(shell hostname -s)`）と `HOSTS_DIR`（既定 `$(ROOT)/hosts`）で host overlay の場所を決める: `$(HOSTS_DIR)/$(HOST)/CANDIDATES_HOST`。例: `HOME=$SANDBOX make -C home deploy HOST=iMac-2020`、`HOME=$SANDBOX make -C home deploy HOST=fake HOSTS_DIR=/tmp/x`。
- テストは `home/tests/test_host_overlay.sh`（POSIX sh、`set -eu`、sandbox の HOME だけを使い、実 HOME を触らない。失敗時は非 0 で終了）。担当は tester。
- 実装者は `home/Makefile` の `test` ターゲットから、`home/tests/test_host_overlay.sh` があれば `test_deploy.sh` の後に実行するようにする。

## 前提となる環境操作（Chief が人間の承認を得て実施）
- iMac の devbox を 0.15.1 から MacBook と同じ 0.23.0 に更新する。
- iMac での `make deploy` と `devbox global install` は Chief が実施する（Worker の sandbox からは iMac を操作できないため）。

## 受入条件
1. 変更は `hosts/iMac-2020/` 以下、`home/Makefile`、ルート `Makefile` の `devbox-global-install`、`home/.profile`、`home/.config/fish/config.fish` の SHELL 設定、および必要ならテスト関連ファイルだけ。共有の devbox.json / devbox.lock は変わらない。
2. sandbox の HOME で、`hostname -s` が iMac-2020 のときの deploy 結果: `~/.local/share/devbox/global/default` が `hosts/iMac-2020/.local/share/devbox/global/default` を指す。それ以外の host 名では従来どおり `home/.local/share/devbox/global/default` を指す。（hostname を差し替えてテストできるようにしてよい）
3. 2 回続けて deploy しても結果が同じ（冪等）。iMac で既存の共有側 link がある状態から deploy しても、iMac 用に張り替わる。
4. `make test` が成功する（既存テストを壊さない）。
5. iMac で `devbox global install` が成功し、新しいログイン対話 fish と zsh のどちらでも「out of date」警告が出ない。fish、direnv、fzf、rg、jq が使える。
6. MacBook で `devbox global install` 後、同じく警告が出ず、deploy 結果が変わらない。
