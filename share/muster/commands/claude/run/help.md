# desc
Open the persistent Opus participant in Claude Code.
# opt help
Display help for `muster claude run`.
# opt slug
Set the window slug.
# man
## DESCRIPTION
`muster claude run` opens a Claude Code participant in a full-screen tmux popup.
Muster creates the session ID automatically and uses `Ping.` to initialize the
conversation. Later process launches resume that ID. Closing the popup detaches
it; opening it again returns to the same process and conversation. The participant
address is `<slug>-opus`; the profile, UUID storage and launcher command remain
Claude Code. A legacy `<slug>-claude` tmux session must be stopped first to avoid
two processes writing the same transcript. Run `muster claude migrate-address`
while cold if legacy mailboxes remain.
## OPTIONS
> options
