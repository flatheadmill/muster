# desc
Adopt the current system prompt in an existing main Codex thread.
# opt help
Display help for `muster codex adopt-system-prompt`.
# opt slug
Adopt the system prompt for this window's main Codex thread.
# man
## SYNOPSIS
```synopsis
-s <slug> | --slug <slug>
[-h | --help]
```

## DESCRIPTION
`muster codex adopt-system-prompt` creates a persistent fork of an existing
main Codex thread using the current output of `muster prompt base`. The fork
retains the conversation history and becomes the window's standing thread.

The operation is deliberately cold. Stop the window's Codex TUI and its
collaboration popup first. The command also refuses a queued nudge or a thread
that is not idle.

After verifying the fork, Muster saves the old thread ID as
`sid.previous.json` beside `sid.json` and atomically installs the fork's ID.
The old thread and transcript remain available for recovery.

```zsh
muster codex adopt-system-prompt --slug widget
```
## OPTIONS
> options
