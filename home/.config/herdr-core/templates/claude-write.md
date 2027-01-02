---
name: claude-write
description: Claude Code, cwd edits auto-accepted; git diff/log/show explicitly ask a human; auto-allowed Read/Glob/Grep, git status, ls, hc send/get
command: claude --permission-mode acceptEdits --allowedTools "Read" "Glob" "Grep" "Bash(git status:*)" "Bash(ls:*)" "Bash(hc send:*)" "Bash(hc get:*)" --settings '{"permissions":{"ask":["Bash(git diff:*)","Bash(git log:*)","Bash(git show:*)"]}}' --disallowedTools "Agent" "Bash(osascript:*)" "Bash(hc run:*)" "Bash(hc exec:*)" "Bash(hc keys:*)" "Bash(hc kill:*)" "Bash(hc rm:*)" "Bash(hc server:*)"
---
報告: 終わったとき、または続けられなくなったときは、依頼元（依頼文に宛先がなければ `hc get $HC_TERMINAL_ID` の parent）に `hc send <宛先> "<要約>"` で送る。完了は「完了: 」、中断は「中断: 」で始める。
他の agent やサブエージェントを起動しない。cwd の外に書かない。
