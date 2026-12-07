# desc
Inspect Codex base and participant instructions.
# opt help
Display help for `muster prompt`.
# man
## SYNOPSIS
```synopsis
command [arguments]
```

```synopsis
[-h | --help]
```

## DESCRIPTION
`muster prompt` exposes the two instruction layers Muster supplies to Codex.

```zsh
muster prompt base
muster prompt seat --slug <slug> --seat <seat>
```

Muster's prompt system has two instruction layers.

### Base instructions

The output of `muster prompt base` comes from
`~/code/athenaeum/docs/system-prompt.md` and becomes the base instructions when
Muster creates a main Codex thread. The prompt is snapshotted with the thread's
local state. An existing thread keeps the base instructions with which it was
created; editing `system-prompt.md` does not change that thread. Astra and Sol
seats receive the same short base instructions in place of Codex's
model-supplied behavior instructions. Other named seats retain the
model-supplied base.

To move an existing main thread onto the current base instructions without
losing its conversation history, stop its Codex TUI and collaboration popup,
then run:

```zsh
muster codex adopt-system-prompt --slug <slug>
muster codex adopt-system-prompt --slug <slug> --seat astra
muster codex adopt-system-prompt --slug <slug> --seat sol
```

The cold adoption command creates and verifies a persistent fork, saves the old
thread ID in `sid.previous.json`, and installs the fork as the standing thread.

### Developer instructions

Window and participant context belongs in optional developer-instruction files:

```text
~/code/athenaeum/projects/<slug>/system-prompts/main.md
~/code/athenaeum/projects/<slug>/system-prompts/<seat>.md
```

The bare main participant receives `main.md`. A named participant such as
`<slug>-astra` or `<slug>-sol` receives `astra.md` or `sol.md`. Each participant
receives only its own file; a missing file contributes no developer
instructions.

Inspect one file through the same naming rules Muster uses:

```zsh
muster prompt seat --slug <slug> --seat main
muster prompt seat --slug <slug> --seat astra
```

Muster reads the participant's developer instructions when creating, resuming,
probing, nudging or forking its thread. They are not included in the output of
`muster prompt base` and do not require a history-preserving prompt adoption.
Restart the shared app-server before the next resume when a running server has
retained an older resume configuration.
## OPTIONS
> options
