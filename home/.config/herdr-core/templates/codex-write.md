---
name: codex-write
description: Codex, sandbox workspace-write (cwd), no network; -a on-request (leaving the sandbox needs human approval); reports as final answer
command: codex --no-daemon -s workspace-write -a on-request
---
報告: この環境はネットワークがなく hc を使えない。結果は最終回答に書く。完了は「完了: 」、中断は「中断: 」で始める。
他の agent やサブエージェントを起動しない。cwd の外に書かない。
