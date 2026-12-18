# HANDOFF

## 2026-12-18: 残件の整理（完了）

- `home/.claude/settings.json` の modelSettings の並び替え（7db23f7）、`TODO/herdr-chief-workflow.md`（3e66ad7）を commit。
- `home/.config/herdr/.plugins.lock` は herdr の実行時ロック（空ファイル）なので `home/.config/herdr/.gitignore` で無視（ef526bf）。
- マージ済みのローカル branch `wktr-tt`・`wktree-test` を削除。
- iMac の未追跡 `.config/`・`error.txt` は未対応（触っていない）。

## 2026-12-18: devbox の out of date 警告（Intel iMac 用 lock、完了）

- 仕様: `docs/specs/devbox-intel-host-lock.md`。調査は Researcher（nixpkgs 26.11 が x86_64-darwin を廃止、26.05 が最後）。
- iMac 用の devbox global を `hosts/iMac-2020/.local/share/devbox/global/default/` に置き、CANDIDATES_HOST で PARTIAL_LINKS より優先（`home/Makefile` の `SHARED_PARTIAL_LINKS`）。22 パッケージを 26.05 の flake 参照で固定し、`nixpkgs.commit` で stdenv も 26.05 に固定。lock は iMac で生成。
- 実装 developer-codex、テスト tester-claude（`home/tests/test_host_overlay.sh`、16 件、ミュータント M1・M4 を検出）。
- 残る警告の原因は devbox の `is_fish`（`$SHELL` で判定、最後に install したシェル以外で警告）。対処: install は `SHELL`=fish で行う、zsh の shellenv に `-q`、`config.fish` の SHELL を `status fish-path` に（`which fish` は PATH に fish がないと空）。
- MacBook・iMac とも、新しいログイン fish / zsh（PATH に fish がない場合・ある場合）で警告 0。iMac で fish 4.7.1・direnv・fzf は devbox、rg は Homebrew、jq は /usr/bin。
- レビュー: reviewer-copilot。指摘 4 件のうち 2 件を修正（39334c0）: devbox の状態を書き換える入口（`devbox-global-install`・`packages/update`・`devbox/cleanup`）を共通の `DEVBOX_SHELL` で fish として実行、`deploy/dry-run` を `SHARED_PARTIAL_LINKS` で表示。見送り: 設定内容の静的テスト（実機で確認済みのため）、受入条件 1 に SPEC を含める件（SPEC は Chief 管理）。
- 見送り（人間が 2026-12-18 に決定）: iMac の `deploy/dry-run` に host overlay のリンクが表示されない（dry-run は元々 host overlay を表示しない）。
- MacBook・iMac・GitHub は ef526bf でそろっている（2026-12-18）。
- 補足: レビュー中に reviewer-copilot がシェル実行の許可を求めて停止。拒否は `hc keys` の選択が確定せず、esc で閉じてから `hc send` で読み取りのみを指示した。
- 2027 年問題（決定 2026-12-18）: iMac（メディアサーバ・定期ジョブ）は当面 macOS + devbox 26.05 固定のまま使う。重大なセキュリティ問題が出たとき、または 2027 年夏ごろに Linux へ移行する（候補: t2linux の Ubuntu/Fedora、NixOS。T2 チップのためセキュアブート解除と追加ドライバーが要る。要調査）。
  - 根拠（Researcher、2026-12-18）: nixpkgs 26.05 の x86_64-darwin ビルドは 2026-12-31 まで、26.11 は非対応。Homebrew は 7.0.0（2026-09-13）で Intel が Tier 3（新 bottle なし）、2027-09-01 以降は Intel で brew 自体が動かない予定（brew.sh 5.0.0/6.0.0/7.0.0、docs.brew.sh/Support-Tiers）。cache.nixos.org の保持期間は明文化されていない。
  - 退避: iMac の `~/nix-backup/devbox-2605`（devbox profile の closure と 26.05 の stdenv、file:// のバイナリキャッシュ）。作成スクリプトは同じ場所の `backup-devbox-2605.sh`。復元は `nix copy --all --from file://$HOME/nix-backup/devbox-2605 --no-check-sigs`。

## 2026-12-11: Chief の調査範囲と Researcher（完了）

- 仕様: `docs/specs/herdr-chief-research.md`。決定: Chief は小さな読み取り調査だけ、Web や広い調査は `researcher-claude` に委譲（レポートは cwd 配下の指定ファイル、要約は 10 行以内で hc send）。環境操作は人間の承認を得て Chief が実行してよい。
- 試行で判明: この Claude Code には WebFetch が直接ないため、Researcher は web-fetch サブエージェントだけを例外として使う（人間が決定）。取得手段の制限がないと `gh api` を試して止まった。新しいフォルダでは Claude Code の信頼ダイアログが出る。
- 担当: 実装 rs-dev〜rs-dev4（developer-codex, main 上）、試行 rs-try / rs-try2（researcher-claude）、レビュー rs-review（reviewer-claude、重大なし・指摘はすべて反映）。
- 未 commit のまま残しているもの: `home/.claude/settings.json`（今回の作業外の変更）、`TODO/herdr-chief-workflow.md`。

## 2026-12-08: iMac の fish で `__z_add` が見つからない（完了）

- 原因: 03fec68（2026-01-04）で fish をファイル単位のリンクに移行したとき Fisher のプラグインを削除し、iMac では `make fish` を再実行していなかった。iMac のログインシェルは zsh のため、95046c0（2026-12-07）で Herdr のターミナルが fish になるまで表面化しなかった。
- 対応: iMac で `make fish` を実行（Fisher・z・fzf を導入）。dotfiles の差分なし。初回の `fisher install jorgebucaran/fisher` が fish_plugins を読んで z/fzf も入れようとし、conf.d と衝突したと表示されるが、続く退避付きの install で成功する。
- 検証: iMac のログイン対話 fish で `cd` してエラーなし、`__z_add` と `__fzf_cd` が定義済み。
- 未解決: iMac の dotfiles に追跡外の `.config/iterm2/` と `error.txt`（11/30 作成、今回とは無関係）が残っている。

## 2026-12-07: fish 起動時の direnv hook エラー（完了）

- 原因: `config.fish` の `eval (direnv hook fish)` が hook を 1 行に連結し、direnv 2.38.2 で入った `#` コメント以降が消えて `end` 不足になっていた。direnv は 13bb102（2026-11-26）で 2.37.1 → 2.38.2。MacBook の devbox profile は 11/30 18:14 生成。
- 修正: 6cd12f6 `direnv hook fish | source` に変更。実装 direnv-dev（developer-codex, main 上）。push 済み、iMac は HTTPS で pull 済み。
- 検証: MacBook（direnv 2.38.2）と iMac（2.37.1、Intel で固定）でログイン対話 fish を起動し、エラーなしで hook 関数が定義されることを確認。

## 2026-12-07: hc-chief のセッション再開（完了）

- 仕様: `docs/specs/hc-chief-resume.md`。決定: session ID をフォルダごとに記録して `--resume`（`--continue` は不採用）、再開時は短い再開指示、新規は `hc-chief --new` とメニュー「Chief (new)」。
- 担当: 実装 cr-dev（developer-codex, branch chief-resume-impl）、テスト cr-test（tester-claude, branch chief-resume-test）、レビュー cr-review（reviewer-copilot, main 上）。worktree と branch はマージ後に削除済み。
- 検証: テスト 28 件すべて成功、ミュータント 7 種すべて検出、受入条件 12 は本物の Claude Code で再起動して前回の会話が表示されることを確認。
- 未解決（レビューの軽微指摘、未対応・人間の判断待ち）:
  - 記録ファイルのパスがディレクトリだと `mv` がその中に入り、記録されない（手で作らない限り起きない）。
  - `uuidgen` の出力を UUID 形式として検証していない。
  - 改行を含むフォルダ名では再開できない。
  - テスト不足: 新規起動で本文が空のときの `--` 省略、フォールバック時の終了コード、引数の特殊文字。
- 次の一手: 上の軽微指摘を直すかどうかを人間が決める。

## 2026-12-07: Herdr ターミナルを fish に（完了）

- `home/.config/herdr-core/config.toml`（PARTIAL_LINKS）。MacBook と iMac に deploy 済み。実装 fish-dev（developer-codex）。
- iMac の `git pull` は hc exec 経由だと SSH 鍵が使えず、HTTPS URL で取得した（iMac の origin/main 参照は古いまま）。

## 2026-12-07: Herdr テーマ solarized-light-hc（目視確認待ち）

- 仕様: `docs/specs/herdr-solarized-light-hc.md`。実装 sol-dev（developer-codex）。Chief の検算で全条件 OK。
- `herdr-app do app.theme --name solarized-light-hc` で main レイアウトのライト側に設定済み（ダーク側は graphite）。
- 未確認: 人間による vim の目視確認。macOS がダークモードのときは graphite になる。
