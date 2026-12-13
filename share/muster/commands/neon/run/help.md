# desc
Open or resume a Neon conversation.
# opt help
Display help for `muster neon run`.
# opt slug -- name
Set the window slug. Required.
# man
## DESCRIPTION
`muster neon run` attaches to the window's private tmux session on
`muster-neon`, starting it when needed. Detaching the popup leaves the
session running. Both registration and the interactive TUI use
`gemini-4-neon-xhigh` from `~/pane/<slug>` with `~/code` and Muster's state
root added as workspace directories. Muster also grants scoped write permission
to its state root because Antigravity's macOS terminal sandbox otherwise leaves
hidden home-directory workspaces read-only. Together these let sandboxed
`muster messages` commands reach their inboxes and update their cursors.
Antigravity keeps its other trust and permission settings.

The first launch sends one noninteractive `Ping.` to obtain the conversation
UUID. Muster records it in `neon/<slug>/sid` under its state root. Every TUI
launch selects that exact UUID, never the most recent conversation.

If registration fails, inspect the private `bootstrap.json` and
`bootstrap.stderr` in the same directory. Stop the private session before
recovery. Check Antigravity's conversation list and restore the confirmed
UUID in `sid`. Only if no conversation was created, move the incomplete
directory aside to permit a new Ping. Muster never retries an incomplete
registration or replaces an invalid ID automatically.

The pane sets `MUSTER\_WINDOW\_SLUG=<slug>` and `MUSTER\_SLUG=<slug>-neon`.
Neon uses the one-shot `muster messages listen --slug "$MUSTER\_SLUG"` as a
background task, not `messages monitor`. After exit zero it re-arms first,
then reads the complete batch once. A listener failure leaves the listener
down for repair rather than falling back to polling.
## OPTIONS
> options
