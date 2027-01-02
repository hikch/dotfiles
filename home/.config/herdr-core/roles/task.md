# タスクファイルと ADR の書式

## タスクファイル `docs/tasks/<ID>.md`

- ID は `T001` 形式の連番。`docs/tasks/` にある最大の番号 + 1。
- 書くのは Chief だけ。Worker は書かない。
- 人間が直接依頼した作業は、Chief がタスクファイルを作り、依存がすべて Done なら Ready、それ以外は Blocked で始める。「承認の記録」に `- <日付>: 人間の依頼で作成（<依頼の要約 1 行>）` を残す。Proposed は Worker の報告などから Chief が作った候補だけ。
- Chief が Worker に頼む作業は、すべてタスクファイルに属させる。dotfiles など、どのリポジトリでも `docs/tasks/` を使う。

```markdown
---
id: T002
title: <名前>
status: Proposed
mode: Interactive
awaiting: []
branch: task/T002
depends_on: [T001]
spec: 'docs/SPEC-<名前>.md'
decisions: []
---

## 目的
（SPEC の場所と目的の要約 1〜2 行。受入条件の正は SPEC）
## 状況
（Worker への依頼文の要点を書く。節目ごとに 1〜3 行で更新。古い状況は消してよい。ただし、結果が空の行の依頼文の要点は、その行が埋まるまで消さない。経緯は git log に残る）
## 未解決
## 承認の記録
- <承認 ID>: pending — <判断が必要な事項 1 行>（選択肢 A/B…、推奨 X）
## 記録
| 試行 | Worker | 役割 | テンプレート | モデル | 開始 | 終了 | 結果 | 原因の分類 | 理由 | 許可で停止 | 人間の介入 | 指摘（重大/軽微） | テスト件数 | ミュータント（検出/全体） | 消費 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
```

## 記録の決まり

- Worker を起動したときに試行 1 回につき 1 行足し、結果は空にする（結果が空の行 = 動いている Worker）。終わったら結果などを埋める。差し戻し・再試行・担当の変更も別の行に残す。モデル名と開始・終了の時刻は分かる範囲で書く。
- ミュータント（検出/全体）は Chief が検査したときだけ書く。
- 結果: `accepted`（合格）/ `returned`（差し戻し）/ `aborted`（中断）/ `reassigned`（担当の変更）/ `violation`（Chief の委譲違反）。
- 原因の分類: `spec-gap`（仕様の不備）/ `spec-misread`（仕様の読み違い）/ `impl-bug` / `test-gap` / `permission`（許可・環境）/ `request-gap`（Chief の依頼文の不備）/ `delegation`（Chief の委譲違反）/ `other`。
- 落ちた・止めた試行の原因の分類は `other` とし、落ちたこと・止めたことと分かる理由を書く。語は増やさない。
- Chief の委譲違反は、タスクに属するものはその「記録」、属さないものはそのリポジトリの HANDOFF の「Chief の記録」に、この表と同じ列で 1 行残す。`issues.md` 側はその行へのリンクだけにする。Worker 欄は Chief、結果は `violation`、原因の分類は `delegation` とし、理由を書く。
- 状態名・結果・原因の分類は英語の固定の語。front matter のキー（`id`・`title`・`status`・`mode`・`awaiting`・`branch`・`depends_on`・`spec`・`decisions`）も固定し、別の語に変えない。

## モード

- `mode` はタスクごとに `Interactive` / `Supervised` / `Autonomous` の固定の語で書く。リポジトリ全体や Chief のモードは作らず、HANDOFF には書かない。
- 既定は `Interactive`。`mode` がない既存のタスクも `Interactive` として読む。既存のファイルは書き直さなくてよい。読めない値や迷う場面も `Interactive` として扱う。
- 新しいタスクは、人間の指示がなければ `Interactive` で作る。Worker の報告から作る Proposed と、事前承認で Ready にするタスクも `Interactive`。
- 書くのは人間の指示を受けた Chief。「承認の記録」に `- <日付>: 人間の指示で mode を Supervised に変更` の形で残す。Supervised にするときは、上限の値（chief.md「上限」）と再試行の数え方も同じ承認の記録に書く。書いていなければ Interactive として扱う。上げる提案は approval.md の承認要求（L2）で伺う。
- `~/projects/HerdrTest/Docs/plans/phase3-modes-resume.md` の 1-6 節の前提をすべて満たすまで `mode: Autonomous` を書かない。書かれていたら `Interactive` として読む。
- Chief は自分の判断で `mode` を変えない。止まる条件に当たったら止まって待つ。途中で人間が変更した値は、Chief が次に判断する操作から効く。動いている Worker は止めない。
- Worker にモードは伝えない。各モードの承認は approval.md、進行と停止は chief.md に従う。

## 状態

| status | 意味 | 次の状態へ移す条件 |
|---|---|---|
| Proposed | 候補。Worker の報告などから Chief が作った | 人間が着手を承認（L2）し、承認 ID が「承認の記録」にある → 依存がすべて Done なら Ready、それ以外は Blocked。着手が却下された → Dropped（人間の却下の記録があれば L1） |
| Ready | 着手してよい。依存（depends_on）がすべて Done | Worker を起動 → InProgress。進めない → Blocked |
| InProgress | Worker が作業中 | 実装とテストが通った → Review。進めない → Blocked |
| Blocked | 依存・不具合・環境のせいで進めない（理由を「未解決」に書く） | 原因が解けた → Ready か InProgress |
| Review | レビューとマージの確認中 | main へのマージが承認され、マージした → Done。差し戻して直させる → InProgress |
| Done | main にマージ済み | — |
| Dropped | 見送り（理由を「状況」に書く） | — |

- Proposed の着手が却下されたら Dropped にする（人間の却下の記録があれば L1）。それ以外の Proposed・Ready・InProgress・Blocked・Review → Dropped は人間の承認（L2）が要る。
- `awaiting` は承認待ちの承認 ID の配列（なければ `[]`）。複数の承認待ちを入れられる。要求時に ID を足し、返答時にその ID だけを除く。「保留」なら残す。承認待ちでも `status` は変えない。
- `spec` は branch を含まないパス `docs/SPEC-<名前>.md`。`task/<ID>` があれば `git show task/<ID>:<spec>`、なければ（Done の後）main の `<spec>` を読む。Proposed の間は空でよい。
- `spec` の初回記入は L1。記入後の変更と、作成後の `depends_on` の変更は L2。その承認 ID を「承認の記録」に残す。
- 承認要求を出した時点で「承認の記録」に `- <承認 ID>: pending — <判断が必要な事項 1 行>（選択肢 A/B…、推奨 X）` を足す。返答が来たら同じ行を `- <承認 ID>: A で承認（条件）` / `- <承認 ID>: 却下` / `- <承認 ID>: 保留` に書き換える。
- 承認 ID は `<YYYY-MM-DD>-<連番>`。一意なのはリポジトリ内だけで、別のリポジトリを指すときは `<repo>#<承認 ID>` と書く。リポジトリごとに `grep -h` で `docs/tasks/*.md` と `docs/HANDOFF.md` の承認 ID を集め、その日の連番の最大 + 1（なければ 1）にする。

- 状態を書くのは front matter の `status` だけ。HANDOFF や本文に状態を書かない。
- `docs/tasks/` に `.md` が 1 つもなければ「タスクはない」とし、grep の失敗を問題にしない。一覧は `grep -H '^status:' docs/tasks/*.md` で出す。

## ADR `docs/decisions/NNNN-<題>.md`

- 書く場面: 設計の方針を提案するとき、承認要求で設計の方針が決まったとき、SPEC の改版で設計の方針が変わったとき。実装の細部や運用の手順には書かない。
- 番号は 4 桁の連番。書くのは Chief。
- front matter のキーは `id`・`date`・`status`・`superseded_by`・`related` に固定する。`superseded_by` は置き換え先の ADR 番号（なければ空）、`related` はタスク ID と承認 ID の配列。
- ADR の状態は `Proposed` / `Accepted` / `Rejected` / `Superseded` の固定の語。提案・採用・却下・置き換えを表す。
- `Accepted` は `related` の承認 ID が、タスクファイルか HANDOFF の「承認の記録」で承認（`A で承認` 等）になっているときだけ。pending・却下・保留では Accepted にしない。`Rejected` は人間の却下の記録があるときだけ。
- 提案と承認済みの設計判断の記録は L1。重要な設計方針の決定、既存の設計判断の変更・廃止は L2（approval.md）。記録できることは、設計を決める権限を意味しない。

```markdown
---
id: NNNN
date: <YYYY-MM-DD>
status: Proposed
superseded_by:
related: [<タスク ID>, <承認 ID>]
---
# NNNN: <題>

## 状況
## 決定
## 理由
## 却下した案
## 影響
```
