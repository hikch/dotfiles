# SPEC: Quint を MacBook で使えるようにする

## 目的
Quint（仕様記述言語、TLA+ 系）を MacBook（Apple Silicon）で使えるようにする。CLI（typecheck / run / test / verify）と、Vim（coc.nvim）での LSP を含む。Intel iMac は対象外。

## 背景
- 人間の決定（2026-12-21）: 対象は MacBook だけ。`quint verify` も使う。Vim で LSP を使う。
- 調査: Researcher（2026-12-21）。
  - nixpkgs に `quint` 0.33.1 と `jdk21` がある。quint 0.33.1 の `verify` は Apalache 0.62.4 を使い、JDK 21 以上が必要。nixpkgs の quint は Apalache を同梱し（`QUINT_HOME` が store 内の `share/quint`）、ダウンロードしない。Apalache は PATH 上の `java` を使うので `jdk21` が要る（Chief が MacBook で確認、2026-12-21）。
  - 言語サーバは npm の `@informalsystems/quint-language-server`（実行ファイル `quint-language-server`、引数 `--stdio`、Node 18 以上）。nixpkgs にはない。
  - 公式の Vim 用ファイルは `editor-plugins/vim/quint.vim`（syntax 定義だけ、Apache-2.0、quint-co/quint の 04cec329d28f）。ftdetect はない。拡張子 `.qnt`、filetype `quint`。
- Vim は dein + coc.nvim。LSP は `home/.vim/coc-settings.json` の `languageserver` に登録する（既存例 `elmLS`）。`~/.vim` は `home/.vim` への symlink。

## 変更
1. `home/.local/share/devbox/global/default/devbox.json` の `packages` に `"quint": "latest"` と `"jdk21": "latest"` を加える。既存の書式（キーの整列、値の位置そろえ、アルファベット順）に合わせる。`devbox.lock` は Chief が MacBook で install して更新する。
2. `home/.vim/coc-settings.json` の `languageserver` に `quint` を加える:
   - `command`: `"npx"`、`args`: `["-y", "@informalsystems/quint-language-server", "--stdio"]`、`filetypes`: `["quint"]`、`rootPatterns`: `[".git"]`。
   - 既存の `elmLS` とコメント、他の設定は変えない。
3. `home/.vim/ftdetect/quint.vim`（新規）: `*.qnt` を filetype `quint` にする（`autocmd BufRead,BufNewFile *.qnt setfiletype quint`）。
4. `home/.vim/syntax/quint.vim`（新規）: Chief が取得した公式ファイル（scratchpad の `quint-dl/quint.vim`）をそのまま置き、先頭に出典（`https://github.com/quint-co/quint/blob/04cec329d28f/editor-plugins/vim/quint.vim`）と Apache-2.0 の旨をコメントで加える。本文は変えない。
5. 共有 devbox 以外のファイル（iMac 用の `hosts/iMac-2020/` 、`home/Makefile`、ルート `Makefile`、fish・zsh の設定）は変えない。

## 受入条件
1. 変更は上記のファイルだけ。`devbox.json` と `coc-settings.json` は有効な JSON（coc-settings.json は既存どおりコメント付き JSONC）。
2. MacBook で `make devbox-global-install` 後、`quint --version` が 0.33 系、`java -version` が 21。
3. 小さなサンプル仕様で `quint typecheck`、`quint run`、`quint test`、`quint verify` が成功する。
4. Vim で `.qnt` を開くと `filetype=quint` で色が付き、coc の quint 言語サーバが起動し、型エラーが診断として表示される。
5. 新しいログイン fish / zsh で devbox の out of date 警告が出ない。`make test` が成功する。
6. iMac は pull 後も devbox の警告が出ず、iMac 用 devbox.json は変わらない。
