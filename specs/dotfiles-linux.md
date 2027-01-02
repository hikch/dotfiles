# SPEC: dotfiles の Linux（NixOS）対応と既存の不具合の修正

## 目的
通常の bootstrap と `make deploy` で、macOS（MacBook Air M4、Intel iMac）と Linux（NixOS の dev-server、一般的な Linux）の両方に個人の作業環境を作れるようにする。既存の設計（CANDIDATES・EXCLUSIONS・PARTIAL_LINKS・host overlay、POSIX sh の bootstrap）を保ち、互換性の修正だけをする。

## 方針（人間、2027-01-02）
- macOS の既存の動作を変えない。Home Manager は入れない。新しい依存は足さない。新しいツールや設定を dotfiles に足さない。
- OS 固有の処理は、既存の仕組み（`uname` による分岐、存在の確認）と各ツールの標準機能（ssh の `IgnoreUnknown`、devbox のパッケージごとの `platforms` など）で分ける。
- 既存ユーザーファイルの保護（実体のファイル・ディレクトリがあれば deploy を止める）を弱めない。
- ログインシェルと設定ファイルを読むシェルが違う場合（ログインシェルが fish で `sh -l`・`bash -l` が `.profile` を読む、ログインシェルが zsh で fish が `config.fish` を読む、など）でも壊れない。
- 既存の不具合の修正と Linux 対応は commit を分ける（下の E と L）。
- 大きな設計の変更や新しい仕組みが要るなら、実装の前に止まって報告する。

## 実機で確かめた問題（NixOS 26.11、dev-server、2027-01-02、main `a5dee90` 時点の GitHub の bootstrap）
### E: 既存の不具合（OS によらない）
- E1 `bootstrap.sh`: `make deploy` が失敗しても終了コード 0 で終わり、「Could not create directory」と的外れなメッセージを出す。`git clone` が失敗しても deploy に進む。tarball の経路の `$?` は `mv` の結果を見ている。変数の引用符が一部ない。`tar xvz` は `-f -` を付けない。
  - `~/dotfiles` がすでにあるときに止まる（exit 1）のは、既存のチェックアウトを上書きしないための意図とみなし、動作は変えない。メッセージで次の操作（`cd <dir> && make deploy`）を示す。
- E2 `home/Makefile`: `grep -v '^\#'`（HOST_CANDIDATES）で GNU grep が `stray \ before #` の警告を出す。
- E3 ルートの `Makefile`: Homebrew のターゲットが `/opt/homebrew/bin/brew` を決め打ちしている。Intel Mac（`/usr/local`）では `make homebrew`・`make init` が Homebrew のインストーラーを走らせ、`brew/*` は brew を見つけられない。既にある brew（`/opt/homebrew`、`/usr/local`、PATH の順）を使い、どれもないときだけ Homebrew を入れる（Darwin だけ）。
- E4 ルートの `Makefile` の `devbox-install`: devbox がすでに PATH にあっても、毎回インストーラー（`curl | bash`）を走らせる。すでにあれば何もしない。
- E5 `home/Makefile` の `vim`: dein の最新のインストーラー（`installer.sh`）を引数なしで実行している。インストーラーは引数がないと vim と neovim のどちらかを対話で尋ね、端末がないと「Failed to generate 'none' file」で失敗する（dev-server の `make init` で発生）。対話で vim を選ぶと、`KEEP_CONFIG=yes` の既定の動作で `~/.vimrc`（dotfiles へのリンク）を `~/.vimrc.pre-dein-vim` に移し、見本の `.vimrc` で上書きする（macOS でも同じ）。`.vimrc` が必要とするのは `~/.cache/dein/repos/github.com/Shougo/dein.vim` の dein.vim だけなので、インストーラーを使わず git で clone する。`~/.vimrc` を書き換えない。あとの `dein#recache_runtimepath()` は今のまま。
- E6 `home/.vim/rc/dein.toml` の `junegunn/fzf` の `build = "./install --all"`: dein が初めてこのプラグインを入れるとき、fzf のインストーラーが `~/.bashrc` に `[ -f ~/.fzf.bash ] && source ~/.fzf.bash` を足し（リンクを通してリポジトリの `home/.bashrc` が変わる）、`~/.config/fish/functions/fish_user_key_bindings.fish` のリンクを実体のファイルに置き換えて `fzf --fish | source` を足す。そのあとの deploy が「exists as real file/dir」で止まる（dev-server の `make init` で発生。新しいマシンや dein のキャッシュを消した後は macOS でも同じ）。fzf のインストーラーの標準のオプションで、シェルの設定ファイルを変えないようにする（fzf の本体は devbox にもある）。
- E7 `home/Makefile` の `fish`: fisher がすでにあると最初に `fisher update` を実行し、dotfiles が管理する `conf.d/z.fish`・`conf.d/fzf.fish`（リンクの先はリポジトリ）を上流の版で上書きする。後ろの退避と復元は上書きの後の版をしまうので戻らない。2 回目以降の `make fish` で、リポジトリの版（Universal Variables を使わない設定）が上流の版に変わる（dev-server で発生。macOS でも同じ）。fisher の操作の全体で、管理しているファイルを守る。

- E8 `home/.vim/rc/dein.toml` の YankRing の `let g:yankring_history_dir = '~/tmp'`: `~/tmp` がない新しいマシンでは「E482: Can't create file ~/tmp/yankring_history_v2.txt」になり、vim が確認の表示で止まる（dev-server の 2 回目の `make init` で発生）。`~/tmp` があるときだけ使う（macOS の動作は変えない。ディレクトリは作らない）。

### L: Linux 対応
- L1 ルートの `Makefile` の `SHELL := /bin/bash`: NixOS には `/bin/bash` がなく、bootstrap と `make deploy` が止まる（`make: /bin/bash: No such file or directory`）。bash を PATH から探す。macOS では今と同じ bash を使う。
- L2 ログインシェルが fish だと、deploy の前に fish が `~/.config/fish/config.fish`（下の雛形）と空のディレクトリ（`conf.d`・`functions`・`completions`）を作り、deploy が「exists as real file/dir」で止まる。
  - 扱ってよいのは、(a) 中身が fish の雛形とバイト単位で一致する `config.fish`、(b) 空のディレクトリ、だけ。これらは自動で退避（雛形のファイルはバックアップに移す。空のディレクトリは消してよい）してからリンクする。それ以外の実体は今までどおり止まる。
  - 雛形（fish 4.9.3、87 バイト、sha256 `b9785fecbd6437fc391dc9a7190b0e24b6b1b43f19838abd0c0d7b0a75962971`）:
    ```
    if status is-interactive
        # Commands to run in interactive sessions can go here
    end
    ```
    （2 行目の先頭は空白 4 つ。最後に改行）
- L3 `home/.ssh/config` の `UseKeychain yes`: Linux の OpenSSH が「Bad configuration option: usekeychain」で終わり、ssh がまったく使えない。`IgnoreUnknown UseKeychain` で macOS の動作を保つ。
- L4 `home/.profile` の `eval "$(devbox global shellenv -q)"`: ログインシェルが fish だと devbox が fish の書き方を出し、`sh -l`・`bash -l` で「syntax error: unexpected end of file」。`.profile` を読む POSIX のシェルの書き方で出させる。
- L5 `home/.config/fish/config.fish` の `which <cmd> > /dev/null`: GNU which が「which: no <cmd> in (...)」を標準エラーに出し、ログインのたびに大量に表示される。fish の組み込み（`command -q` など）で確かめる。
- L6 devbox global の `devbox.json` の `mas`: macOS 専用で、Linux の `devbox global install` が「not available on the requested hostPlatform」で止まる。devbox の `platforms` で macOS だけにする。`devbox.lock` の `mas@latest` はそのまま使える形にする（macOS の lock を壊さない）。`mas` を外すと残りの 28 個は x86_64-linux で入り、fish から使えた。
- L7 `home/.gitconfig` の `excludesfile = /Users/hu/.gitignore_global`: Linux では存在しないパス。`~/.gitignore_global` にする（git は `~` を展開する）。
- L8 `home/tests/test_deploy.sh` の `#!/bin/bash`: NixOS では実行できない。`#!/usr/bin/env bash` にするなど、macOS と Linux の両方で `make test` が動くようにする。
- L9 ルートの `Makefile` の `claude-mcp`・`agy-mcp`: レシピの bash で `eval "$(devbox global shellenv 2>/dev/null)"` を実行する。環境の `SHELL` が fish だと fish の書き方が出て壊れる（L4 と同じ）。POSIX の書き方で出させる。
- L10 テストの Linux 対応: NixOS の `/usr/bin` と `/bin` には `env` と `sh` しかない。`home/tests/test_linux_compat.sh` は道具を `/usr/bin:/bin:/usr/sbin:/sbin` の固定の PATH で探さず、テストを始めたときの PATH から探す（偽物の道具を入れた一時ディレクトリを先に置く作りは変えない）。`shasum` のような macOS にしかない道具に頼らない。`home/tests/test_wifi_monitor.sh` は macOS 専用の `home/bin/wifi-monitor`（`networksetup` を使う）のテストなので、macOS 以外の `make test` では理由を表示して飛ばす。

### R: レビューの指摘（macOS の既存の動作を保つ）
- R1 ルートの `Makefile` の `homebrew` ターゲットは、これまでどおり実行するコマンドを表示する（先頭の `@` を付けない）。`home/Makefile` の `make fish` は、これまでどおり `fisher update` が失敗しても続けて `fisher install jethrokuan/z jethrokuan/fzf` に進む（conf.d の復元は必ず行う）。
- R2 `make fish` の conf.d の退避ディレクトリは、conf.d（リポジトリの中）ではなく `mktemp -d` の一時ディレクトリに作る。異常終了してもリポジトリに余分なものを残さない。

### 変えないもの（Linux では使えないが、今のままでよい）
- `credential.helper = osxkeychain`（Linux では GitHub 以外の HTTPS の認証で警告が出るだけ。GitHub は T005 の gh）。
- `home/bin` の MacVim へのリンク（Linux ではリンク先がなく、PATH の検索で飛ばされる）。`.shellrc` の MacVim の alias（zsh・bash の対話で vim が使えない。zsh は NixOS の dev-server にない）。
- `/Users/hu/...` を PATH に足す行（存在しないだけ）。
- `herdr-core/config.toml` の `/bin/zsh`、Homebrew・mas・mac-defaults・pmset（Darwin だけのターゲット）。
- これらは README（日本語と英語）に「Linux で使えないもの」として短く書く。

## 受入条件
- A1（E1）: bootstrap は、clone・展開・deploy のどれかが失敗したら 0 以外で終わり、失敗した段階を表示する。成功したら 0。`~/dotfiles` がすでにあれば何も変えずに 0 以外で止まり、次の操作を示す。`dash -n` と `sh -n` を通る。
- A2（E2）: GNU grep で `stray \` の警告が出ない。コメント行・空行の扱いは変わらない。
- A3（E3・E4）: Intel Mac（`/usr/local/bin/brew`）と Apple Silicon（`/opt/homebrew/bin/brew`）の両方で、既存の brew を使う。devbox があれば `devbox-install` は何もしない。
- A4（L1）: `/bin/bash` がない環境でも、ルートの `make deploy`・`make help` が動く。macOS では今と同じ結果。
- A5（L2）: fish の雛形と一致する `config.fish` と空のディレクトリだけがあるとき、deploy は成功し、雛形はバックアップに残る。1 バイトでも違う `config.fish`、空でないディレクトリ、その他の実体があれば、今までどおり止まる。
- A6（L3）: macOS と Linux で `ssh -G <host>` がエラーにならず、macOS では `usekeychain yes` が残る。
- A7（L4）: `SHELL` が fish のときも zsh のときも、`sh -l -c true`・`bash -l -c true` が `.profile` のエラーを出さない。macOS の zsh・fish のログインの PATH は変わらない。
- A8（L5）: Linux の fish のログインで `which: no` が出ない。macOS の fish の動作は変わらない。
- A9（L6）: Linux で `devbox global install` が成功する。macOS（MacBook）の `devbox global install` で `mas` が引き続き入る（Chief が確かめる）。
- A10（L7・L8）: git が `~/.gitignore_global` を読む。`make test` が macOS と Linux（dev-server）で通る（L10）。
- A11: dev-server で、空のホームに近い状態から bootstrap → `make init` 相当（deploy、fish、devbox global）→ 再実行が成功し、2 回目で変化がない（Chief が確かめる）。
- A13（E5・E8）: `make vim` は端末がなくても（標準入力が端末でなくても）止まらずに終わり、`~/.vimrc` のリンクを変えない。dev-server の 1 回目の `make init` では、最後の `vim -c 'call dein#recache_runtimepath()' -c 'q'` が確認の表示で止まり、「Vim: Error reading input, exiting...」で失敗した。
- A14（L9）: `SHELL` が fish でも `make claude-mcp`・`make agy-mcp` の shellenv が壊れない。
- A15（E6・E7）: dev-server で `make init` と `make fish` を 2 回ずつ実行しても、リポジトリの追跡ファイルが変わらず（`git status` が空）、次の `make deploy` が成功する（Chief が確かめる）。
- A12: 既存の macOS の deploy の結果（リンクの一覧）が変わらない（`make deploy/dry-run` の比較、Chief が確かめる）。
