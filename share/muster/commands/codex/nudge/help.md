# desc
Submit one turn to a standing Codex session.
# opt help
Display help for `muster codex nudge`.
# opt slug -- name
The window slug to nudge. Required.
# opt seat -- name
Nudge a named seat instead of the window's default Codex participant.
# opt probe
Configure and resume the thread without starting a turn.
# opt identify
Print the registered thread id without contacting the app-server.
# opt ready
Read the thread from the running app-server. Print its id only if idle or
not loaded, without resuming it or starting a server.
# opt scheduled-thread -- id
Submit stdin directly to the running app-server if the registered thread
still has this id. For the scheduled worker only.
# man
## DESCRIPTION
`muster codex nudge` queues a request for the shared Codex app-server relay. The
relay resumes the selected thread with its window configuration, submits the
prompt read from standard input, and reports when the app-server accepts the
turn. This lets a command running inside a Codex sandbox wake a standing thread
without opening the app-server's Unix socket itself.

Before attaching or starting a turn, Muster restores the main participant's
model and effort saved by `muster codex configure`, or `gpt-6.2-sol` with
`medium` effort when none is saved. Named seats use their own recorded settings.

Message delivery uses this command for bare window addresses and registered
named Codex seats. `--probe`
loads the thread without submitting a prompt and starts the shared daemon and
relay when needed.

The scheduled worker already owns a durable claim, so it uses
`--scheduled-thread` to bypass the replayable relay. This mode preserves
stdin including trailing newlines, needs direct socket access, and never
retries. A lost response does not prove that no turn started.
## OPTIONS
> options
