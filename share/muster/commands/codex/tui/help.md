# desc
Open or resume a window's Codex session.
# opt help
Display help for `muster codex tui`.
# opt slug -- name
The window slug to open or resume. Required.
# opt seat -- name
Open a named seat instead of the window's default Codex participant.
# man
## DESCRIPTION
`muster codex tui` opens the standing Codex thread for a window in the terminal
UI. The default participant creates `~/pane/<slug>` and a thread when the
window has neither. A named seat must first be created explicitly with `muster
codex create`.

The session uses the shared Codex app-server, the window's Wicket MCP endpoint,
and the standard workspace-write configuration. The main participant uses the
preference saved by `muster codex configure`, or `gpt-6.2-sol` with `medium`
reasoning effort when none is saved. A named seat uses its recorded model and
effort. Arguments after `--` are passed to Codex; interactive `/model` choices
last until Muster next reapplies the saved preference.

On attachment Muster checks the selected participant’s unread mailbox. If mail
is waiting, the TUI receives the ordinary mailbox read instruction as its initial
prompt. The check has a three-second deadline. If it times out or fails, Muster
prints a warning and opens Codex. An interrupted turn can leave mail unread
even after its wake was accepted. A TUI left open across an app-server restart
can reconnect directly and bypass this check.
## OPTIONS
> options
