# desc
Print the generic Codex base instructions.
# opt help
Display help for `muster prompt base`.
# man
## SYNOPSIS
```synopsis
[-h | --help]
```

## DESCRIPTION
`muster prompt base` writes the generic Codex base instructions at
`~/code/athenaeum/docs/system-prompt.md` to standard output.

Muster snapshots these instructions when it creates a main Codex thread or a
conventional `astra` or `sol` seat. Other named seats retain Codex's
model-supplied base instructions. See `muster prompt --help` for the complete
prompt system and `muster codex adopt-system-prompt --help` for changing an
existing thread.

```zsh
muster prompt base
```
## OPTIONS
> options
