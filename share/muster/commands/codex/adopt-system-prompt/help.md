# desc
Adopt the current system prompt in an existing Codex thread.
# opt help
Display help for `muster codex adopt-system-prompt`.
# opt slug
Adopt the system prompt for this window.
# opt seat
Adopt the system prompt for this named seat instead of the main thread.
# man
## SYNOPSIS
```synopsis
-s <slug> | --slug <slug> [-n <seat> | --seat <seat>]
[-h | --help]
```

## DESCRIPTION
`muster codex adopt-system-prompt` creates a persistent fork of an existing
Codex thread using the current output of `muster prompt base`. With no seat it
adopts the prompt for the main thread. `--seat` selects a named seat such as
`astra`. The fork retains the conversation history and becomes the
participant's standing thread.

The operation is deliberately cold. For the main thread, stop the window's
Codex TUI and its collaboration popup first. For a named seat, close its Codex
popup. The command also refuses a queued nudge or a thread that is not idle.

After verifying the fork, Muster saves the old thread ID as
`sid.previous.json` beside `sid.json` and atomically installs the fork's ID.
The old thread and transcript remain available for recovery.

```zsh
muster codex adopt-system-prompt --slug widget
muster codex adopt-system-prompt --slug widget --seat astra
```
## OPTIONS
> options
