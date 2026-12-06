# desc
Manage a window's persistent Codex session.
# opt help
Display help for `muster codex`.
# man
## DESCRIPTION
`muster codex` associates a standing Codex thread with each named window. The
default thread works from `~/pane/<slug>` and uses `<slug>` as its message
address. Explicit named seats use the address `<slug>-<seat>` while
sharing the same window directory and Wicket endpoint.

Sessions run through one shared Codex app-server. `muster codex create` creates
a named seat, `muster codex configure` saves the main participant's model and
effort preference, `muster codex adopt-system-prompt` moves an existing main
participant onto a history-preserving fork with the current system prompt,
`muster codex tui` opens a thread in the terminal, `muster codex popup` opens a
named seat in a persistent popup, and `muster codex nudge` submits a turn
without attaching a TUI.

The physical window slug and participant address are distinct.
`MUSTER_WINDOW_SLUG` contains the window name; `MUSTER_SLUG` contains the full
participant address.
## OPTIONS
> options
## COMMANDS
> commands
