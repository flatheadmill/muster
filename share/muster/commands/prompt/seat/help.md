# desc
Print one Codex participant's developer instructions.
# opt help
Display help for `muster prompt seat`.
# opt slug
Read instructions for this window.
# opt seat
Read instructions for this participant name, including `main`.
# man
## SYNOPSIS
```synopsis
-s <slug> | --slug <slug> -n <seat> | --seat <seat>
```

## DESCRIPTION
`muster prompt seat` writes one participant's developer instructions to
standard output. The command reads:

```text
~/code/athenaeum/projects/<slug>/system-prompts/<seat>.md
```

Use the explicit seat name `main` for the bare main participant. Named Codex
seats use their suffix, such as `astra` or `sol`.

```zsh
muster prompt seat --slug patina --seat main
muster prompt seat --slug patina --seat astra
```

A missing optional prompt produces no output and exits nonzero. A path that
exists but is not an ordinary readable file is an error. See
`muster prompt --help` for how seat instructions work with the base prompt.

## OPTIONS
> options
