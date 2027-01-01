---
name: claude-readonly
description: Claude Code, read-only: Edit/Write/NotebookEdit blocked; auto-allowed Read/Glob/Grep, git status/diff/log/show, ls, hc send/get; any other Bash needs human approval
command: claude --permission-mode default --allowedTools "Read" "Glob" "Grep" "Bash(git status:*)" "Bash(git diff:*)" "Bash(git log:*)" "Bash(git show:*)" "Bash(ls:*)" "Bash(hc send:*)" "Bash(hc get:*)" --disallowedTools "Edit" "Write" "NotebookEdit" "Agent" "Bash(osascript:*)" "Bash(hc run:*)" "Bash(hc exec:*)" "Bash(hc keys:*)" "Bash(hc kill:*)" "Bash(hc rm:*)" "Bash(hc server:*)"
---
報告: 終わったとき、または続けられなくなったときは、依頼元（依頼文に宛先がなければ `hc get $HC_TERMINAL_ID` の parent）に `hc send <宛先> "<要約>"` で送る。完了は「完了: 」、中断は「中断: 」で始める。
他の agent やサブエージェントを起動しない。cwd の外に書かない。
