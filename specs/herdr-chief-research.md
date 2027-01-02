# SPEC: Chief の調査範囲と Researcher の追加

## 目的
Chief のセッションを高密度に保つ（判断に要る情報だけを持つ）。大きな調査は Worker に委譲し、Chief は要約だけを受け取る。あわせて、調査と環境操作の担当を明文化する。

## 決定事項
1. Chief が自分で行う調査は、判断に必要な小さな読み取りに限る（目安: 数ファイル・数コマンド。原因調査、既存コードや設定の確認、git 履歴の確認、再現）。
2. 次の調査は Researcher に委譲する: Web 検索や外部ドキュメントの参照、多数ファイルにまたがる調査、選択肢の比較検討、技術選定の下調べ。
3. 環境操作（`make deploy`、`make fish`、`brew`、他マシンでの `git pull` 等）は、人間の承認を得たうえで Chief が実行してよい。
4. Chief はコンテキストを節約する: 長い出力は `head` / `tail` / `grep` 等で絞って読む。Worker の画面は必要な行数だけ読む。Researcher の詳細レポートは必要な節だけ読む。

## 変更するファイル（作業範囲）
- `home/.config/herdr-core/roles/chief.md`（編集）
- `home/.config/herdr-core/roles/researcher.md`（新規）
- `home/.config/herdr-core/templates/researcher-claude.md`（新規）
- 他のファイルは変更しない。

## chief.md への追加内容
- 「原則」に、決定事項 1・2・4 を追記する。
- 「安全」または「原則」に、決定事項 3 を追記する。
- 「Worker の選択と起動」の既定の選び方に「調査は `researcher-claude`」を追記する。
- Researcher への依頼には、レポートの書き先（Researcher の cwd 配下のパス）を必ず含める。
- Researcher の結論は鵜呑みにせず、判断に使う点は出典の節で照合する。
- 既存の記述の意味は変えない。

## researcher.md（役割定義）
既存の役割（`architect.md` 等）と同じ文体・粒度で、次を含める。
- Chief から依頼された問いについて調査し、結論を出す。
- 詳細レポートは、Chief が指定したファイルにだけ書く（指定がなければ最終回答に書く）。それ以外のファイルを作成・編集しない。
- レポートの構成: 結論（先頭）、根拠、出典（URL やファイルパス・行番号）、未確認の点。推測と事実を区別する。
- `hc send` で送る要約は、結論と出典の要点だけを 10 行以内にまとめ、レポートのパスを含める。
- 実装コードやテストは書かない。commit しない。サブエージェントや他のエージェントを起動しない。ただし Web ページの本文の取得に限り、web-fetch サブエージェント（Agent ツールの `subagent_type: web-fetch`）を使ってよい（WebFetch ツールが直接ない環境のため）。
- Web の情報は WebSearch と WebFetch（直接ない場合は web-fetch サブエージェント）だけで取得する。curl・gh api・ブラウザ操作（playwright、claude-in-chrome 等）は使わない。
- 認証情報や個人情報を外部サービスへのリクエストに含めない。
- 完了したとき、または詰まったときは、テンプレートで指定された方法で報告する。

## researcher-claude.md（テンプレート）
- frontmatter: `name: researcher-claude`、`description`（Researcher (Claude Code) の概要。Web 検索可・指定ファイルにだけレポートを書く・hc send で報告、が分かること）、`command`。
- `command`: `claude --permission-mode acceptEdits --allowedTools` に、既存テンプレートと同じ役割ファイルの Read 許可 2 つ、`WebSearch`、`WebFetch`、`Agent(web-fetch)`、`Bash(git status:*)` `Bash(git diff:*)` `Bash(git log:*)` `Bash(git show:*)` `Bash(ls:*)` `Bash(hc send:*)` を加える。
- 本文: 既存テンプレート（`reviewer-claude.md`）と同じ構成で、役割ファイル `researcher.md` を読む指示、報告の先頭に `[role: researcher]`、報告方法（hc send で要約、長い内容はレポートファイル）、コマンドを1つずつ単独で実行する注意を書く。

## 受入条件
1. 変更は上記 3 ファイルだけ。
2. `hc templates` に `researcher-claude` が表示され、description と command が上記のとおり。
3. chief.md に決定事項 1〜4 と、調査の既定 Worker（`researcher-claude`）が書かれている。既存の記述が削除・変更されていない（追記のみ。ただし一覧への項目追加は可）。
4. researcher.md に上記の項目がすべて含まれる。
5. Web ページの本文は web-fetch サブエージェント経由で取得でき、curl・gh api・ブラウザ操作（playwright 等）を使わない。
6. 実際に `researcher-claude` を起動して小さな調査を依頼すると、許可の確認で止まらずに Web 検索ができ、指定ファイルにレポートを書き、10 行以内の要約が `hc send` で Chief に届く。
