# SPEC: GitHub の git 通信を gh の認証（HTTPS）にする

## 背景
iMac の Herdr は MacBook から SSH ログインで起動されるため、Herdr のシェルに SSH エージェント（SSH_AUTH_SOCK）がなく、keychain のパスフレーズも使えない。GitHub への fetch/push が `Permission denied (publickey)` で失敗する。gh はログイン済み（トークンはファイル、scope に repo を含む）で、SSH のセッションでも `gh auth git-credential` が認証情報を返す。

## 変更（触ってよいファイルは `home/.gitconfig` だけ）
1. github.com と gist.github.com の credential helper を gh にする。既存の `[credential] helper = osxkeychain` は残し、この 2 つのホストでだけ空の helper で打ち消してから gh を使う。
   ```
   [credential "https://github.com"]
   	helper =
   	helper = !gh auth git-credential
   [credential "https://gist.github.com"]
   	helper =
   	helper = !gh auth git-credential
   ```
2. GitHub の SSH の URL を HTTPS に読み替える（リポジトリの remote の設定は変えない）。
   ```
   [url "https://github.com/"]
   	insteadOf = git@github.com:
   	insteadOf = ssh://git@github.com/
   ```
3. 既存の節の内容と順番は変えない。追加する節は `[credential]` の直後に置く。インデントはタブ。

## 受入条件
- A1: `git config --file home/.gitconfig --get-urlmatch credential.helper https://github.com` の出力が `!gh auth git-credential`。
- A2: `git config --file home/.gitconfig --get-urlmatch credential.helper https://example.com` の出力が `osxkeychain`。
- A3: `git config --file home/.gitconfig --get-all url.https://github.com/.insteadOf` の出力が `git@github.com:` と `ssh://git@github.com/` の 2 行。
- A4: `git diff main -- home/.gitconfig` が追加の行だけで、削除・変更の行がない。
- A5: `make test` が成功する。
- A6（Chief が iMac で確かめる）: SSH_AUTH_SOCK のない Herdr のシェルで、remote が `git@github.com:hikch/dotfiles.git` のまま、`git ls-remote origin HEAD` と `git push --dry-run origin main` がパスフレーズを聞かずに成功する。

## 制約・既知の点
- gh は PATH から探す（devbox の global）。PATH に gh がない GUI アプリからの GitHub の認証は失敗する（許容する）。
- MacBook でも GitHub の通信が HTTPS になる（人間が了承済み）。
