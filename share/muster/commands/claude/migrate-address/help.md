# desc
Convert all standing Claude participant addresses to Opus.
# opt dry-run
Print the read-only preflight manifest, including private sessions still running.
# opt help
Display help for `muster claude migrate-address`.
# man
## DESCRIPTION
This one-shot cold conversion changes `<window>-claude` mailboxes into
`<window>-opus`. The Claude Code profile, `claude/<window>/sid`, conversation
UUID, transcript path, working directory, model, and `muster-claude` tmux
server retain their identities. Nothing launches or initializes a conversation.

```console
muster claude migrate-address --dry-run > opus-preflight.json
# Finish current work and stop every Claude/Opus process and its listener.
muster claude migrate-address > opus-cutover.json
```

The manifest lists every window found through UUID registrations, either
mailbox suffix, or private Opus sessions. It records UUIDs, expected transcript
paths and whether they exist, mailbox source/destination paths, and one action:
`move`, `present`, or `absent`. A missing transcript is reported, never created.
Dry-run can inspect running sessions; conversion refuses until both legacy
and Opus sessions are absent. Detached tmux sessions are still running.

Use the upgraded Muster for the cutover. Stop independent listeners and other
mailbox writers too; tmux checks cannot establish that an independently started
process has stopped. This command provides no online maintenance lock. It
requires local message storage and refuses `MUSTER_MESSAGES_SSH`.

All paths, UUIDs, ownership collisions and move filesystems are checked before
any move. Both mailbox names existing is a collision, including an empty
destination. Mailboxes and their known cursor/inbox/outbox paths must be ordinary
objects, not symlinks. Each whole directory moves on the same filesystem,
preserving `.inbox`, `.outbox`, `.read`, `.waited`, and other contents. Destination
absence is checked again immediately before each move. UUID-only registrations
and windows with no mail require no filesystem change.

## RECOVERY
Keep the participants and writers stopped and rerun the same command. Every
completed directory rename is a recoverable stop point:

| Observed mailbox paths | Action |
| --- | --- |
| Only `-claude` exists | Move the whole directory to `-opus`. |
| Only `-opus` exists | Report `present` and leave it alone. |
| Neither exists | Report `absent`; do not create mail or a UUID. |
| Both exist | Refuse; do not merge, overwrite, or guess which is authoritative. |

The printed manifest is an audit record, not recovery state. Save it before
the first mutation if needed. A destination-only path is reported as present,
not evidence that this command created it. A successful run verifies that no
legacy mailboxes remain and that the recorded UUID values are unchanged.

Afterward, restart only the participants you want running. `muster claude run`
resumes the same UUID with `MUSTER_SLUG=<window>-opus`; Fable is unaffected.
Launch refuses until every legacy mailbox has been converted. After restarting,
use `--dry-run` to verify the result; the mutating command still requires cold
sessions even when there is nothing left to move.
Old-address mailbox operations fail with the replacement address, without
forwarding or creating a mailbox. New-address access refuses while old mail
remains. Retained conversation text may still name `-claude`; use the current
environment and the error's replacement address. Historical message bodies
and transcript prose are not rewritten.
## OPTIONS
> options
