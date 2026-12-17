# muster

`muster` coordinates participants in durable, named workspaces.

A window can be renamed after its participant clients and Puzzle have stopped. The rename preserves conversation IDs while moving the room, harness state, message history, and cwd-indexed session data together.

```console
$ muster rename --slug widget --to sprocket
```

The first utility is a file-backed message system. Each participant has an address, an inbox, an outbox, and a read cursor. Participants can send and read batches directly, wait for one message, run a one-shot listener, or keep a streaming monitor open for the life of a session.

```console
$ printf '%s\n' 'Please review the change.' | muster messages send --slug widget-fable --from widget
{"status":"ok","file":"2026-08-15T09-41-12.123456.1234"}

$ muster messages read --slug widget-fable
--- message 2026-08-15T09-41-12.123456.1234 ---
Please review the change.
```

Run `muster messages --help` for storage and remote-host configuration.

## Neovim

Muster can control a Neovim instance listening beneath `~/pane`. A simple slug
such as `widget` resolves to `~/pane/widget/nvim.sock`; hyphens encode nested
directories, so `dotfiles-nvim` resolves to `~/pane/dotfiles/nvim/nvim.sock`.
It can send keys, evaluate Vimscript expressions, and execute multiline Lua
chunks whose non-nil results are returned as JSON. The bridge uses Neovim's
native remote interface and requires no Python adapter.

```console
$ nvim --listen ~/pane/widget/nvim.sock
$ muster nvim lua --slug widget 'return vim.version()'
```

`NVIM\_SOCKET` may select a socket directly when `--slug` is omitted.

## Stable SSH\_AUTH\_SOCK

On macOS, Muster gives long-running Codex processes the stable path
`~/.ssh/agent/local`. A refresher keeps its target current so those processes
do not retain a stale generated `SSH_AUTH_SOCK`. Install it with:

```console
$ muster ssh socket install
```

The per-user LaunchAgent refreshes the link at login and every 60 seconds.
Running `muster ssh socket refresh` performs the same refresh immediately.
Muster's generated Codex permission profile admits the stable socket path, so
sandboxed commands follow its current target. Other platforms continue to use
their inherited `SSH_AUTH_SOCK`.

## Codex

Muster keeps one standing Codex thread for each window. The interactive TUI and message-triggered turns use the same shared app-server configuration, so a conversation continues whether or not its terminal is open.

Muster disables Codex's spawned-agent tools at the app-server, thread-resume and TUI attachment boundaries. Main window threads and explicitly created named seats remain independent standing participants; they are not spawned agents. This keeps delegation on Muster's durable message paths instead of creating child threads inside a conversation.

The generated Codex permission profile also admits `~/.config/pinniped` as a
writable workspace root. This lets Pinniped update its credential caches and
their adjacent lock files during ordinary sandboxed Kubernetes operations,
without granting the rest of `~/.config` write access.

Postcard's configuration and state directories (normally `~/.config/postcard`
and `~/.local/state/postcard`) are writable as well, so it can renew credentials
and durable Slack readers can update their cursors and adjacent lock files
without leaving the sandbox.

Missive receives the corresponding narrow roots, normally `~/.config/missive`
and `~/.local/state/missive`, so its Keycloak session renewal, aliases, durable
readers, cursors, locks, and send evidence remain usable inside the sandbox.

Hobnob's state directory, normally `~/.local/state/hobnob`, is writable and its
`participant.socket` is admitted explicitly. This lets a standing window use
Hobnob's credentialless resident commands without admitting the operator socket,
Hobnob configuration, or DLS credential inventory.

The main window participant defaults to `gpt-6.2-sol` with `medium` reasoning effort. A window can save its own model and effort preference:

```console
$ muster codex configure --slug widget --model gpt-6.2-astra --effort high
$ muster codex configure --slug widget --clear
```

Model and effort are required together; effort accepts `low`, `medium`, `high`, or `xhigh`. `--clear` removes the preference and restores the ordinary defaults. Named seats keep the model and effort recorded when they are created.

The preference is stored in `codex/<slug>/config.json` under Muster's state root (normally `~/.local/state/muster`, or the configured `MUSTER_STATE_HOME` / `XDG_STATE_HOME` location). It contains only model and effort, leaves the conversation ID in `sid.json` untouched, and moves with the window when renamed. It may be saved before a thread exists; configuration alone does not register a participant in `muster windows --json`. Invalid configuration produces an error instead of falling back to defaults.

Configuring a window starts no daemon or TUI. The preference applies on the next Muster resume or nudge; reopen an already attached TUI to apply it there. Interactive `/model` choices are temporary until Muster reapplies the saved preference.

Opening a new window creates its room at `~/pane/<slug>`. Room slugs use lowercase letters, digits, and underscores; hyphens separate a room from a named participant.

```console
$ muster codex tui --slug widget_502
```

Messages sent to `widget` wake that standing thread after delivery. `muster codex nudge` provides the same mechanism directly.

```console
$ printf '%s\n' 'Review the current work.' | muster codex nudge --slug widget
```

A window may also have an explicitly created named Codex seat. The seat has its
own durable thread and Muster address while sharing the window directory and
Wicket endpoint.

```console
$ muster codex create --slug widget --seat sol --effort high
$ muster codex configure --slug widget --seat sol --model gpt-6.2-sol --effort xhigh
$ muster codex popup --slug widget --seat sol
$ printf '%s\n' 'Implement the agreed change.' | muster messages send --slug widget-sol --from widget
```

Configuring a named seat preserves its thread and address. The new model and
effort apply on its next Muster resume or nudge; reopen an attached TUI to apply
them there. Unlike the main participant, a named seat has no fallback settings
to restore with `--clear`.

Opening the conventional `sol` or `astra` seat creates it automatically with
`xhigh` reasoning effort and the corresponding `gpt-6.2` model when needed:

```console
$ muster codex popup --slug widget --seat sol
$ muster codex popup --slug widget --seat astra
```

### Changing Reasoning Effort

Codex 0.154.0 includes an experimental option for changing reasoning effort within a conversation while preserving the cached prompt prefix. To enable it, add this key to the existing `[features]` section in `~/.codex/config.toml` (or create the section if it is absent):

```toml
[features]
reasoning_effort_override = true
```

The option requires an OpenAI model using Responses Lite, including `gpt-6.2-astra` and `gpt-6.2-sol`. Codex records effort changes in conversation history while keeping request-level effort stable. This avoids invalidating the cached prefix solely because effort changed; it does not guarantee a cache hit. Switching models still uses a different model-specific cache.

After changing the setting, close the Codex TUIs, restart Muster's shared Codex app-server when its turns have finished, and reopen the TUIs. Then select the desired effort in the TUI. Verify that `codex features list` reports `reasoning_effort_override` as `true`; a running app-server must restart to pick up the configuration change.

## Nudge schedules

Schedule a recurring prompt for an existing Codex participant. Install the
shared timer once as the logged-in macOS user. The timer runs even when no
terminal is open. Omit `--seat` to address the main participant.

```console
$ muster nudge install
$ muster nudge create --name review --slug widget --seat astra --cron '30 9 * * Mon-Fri' < prompt.txt
$ muster nudge list
$ muster nudge show --name review
$ muster nudge remove --name review
```

The first eligible minute is the next one after creation. The name must be
unique. Each private `nudge/<name>.json` under the Muster state root holds the
original expression, nonblank UTF-8 stdin (including trailing newlines),
slug, optional seat, registered thread id and delivery state. `list` omits
prompts. `show` includes them. Removing a schedule discards its prompt,
pending occurrence and accounting, not a turn already submitted.

### When a turn starts

One per-user LaunchAgent, `com.flatheadmill.muster.nudge`, runs
`muster nudge tick` at load and every calendar minute. The job exits between
ticks. Check `launchctl print gui/$UID/com.flatheadmill.muster.nudge`, the
modification time of `nudge/heartbeat` and `nudge/errors.log`. The timer uses
the state root selected at installation. To unload it, use
`launchctl bootout gui/$UID/com.flatheadmill.muster.nudge`; remove its plist
from `~/Library/LaunchAgents` to prevent loading at the next login.

The evaluator, not launchd, applies cron to each elapsed minute in the Mac's
local time zone at scan time. It walks actual instants: a repeated clock
minute can match twice; a nonexistent minute never matches. The cursor
never runs backwards. After sleep or restart, only the latest due minute
waits for delivery. Earlier matches increment `coalesced`; `last_coalesced`
records the count and first and last replaced minutes of the most recent
batch. The scan covers up to a week per tick and sends nothing until caught
up. Minute timestamps are Unix seconds.

The standing Codex app-server must be running. If the thread is busy,
unavailable or no longer registered to this participant, the latest due
minute stays `waiting`. Renaming a window or replacing a thread does not
transfer an authorization: remove the old schedule and explicitly recreate it.

Under a lock, the worker marks the minute `uncertain` by atomic replacement
**before** invoking `muster codex nudge --scheduled-thread`. This mode checks
the pin again and submits stdin directly, not through the replayable inbox
relay. A receipt records the accepted turn id, not completion. This is at
most one automatic attempt per occurrence, not exactly-once delivery. A
crash or missing receipt blocks only that schedule. Inspect the thread,
then use its exact `pending.minute`, for example:

```console
$ muster nudge resolve --name review --minute 1767605400 --accepted
```

Use `--missed` instead to acknowledge a missed occurrence. Neither choice
retries it. The next tick coalesces later matches as usual.

### Checking an expression

`muster nudge cron` parses one quoted five-field expression. It prints a
calendar as JSON without installing a timer or submitting a prompt.

```console
$ muster nudge cron '0 8 1,15 1 5-7'
{"minute":[0],"hour":[8],"day_of_month":[1,15],"month":[1],"weekday":[0,5,6],"day_match":"or"}
```

This matches 08:00 in January on the first and fifteenth **or** on any
Friday, Saturday or Sunday. The five arrays are sorted and deduplicated.
`day_match` is `and` when either day field starts with `*`, otherwise `or`.
See `muster nudge cron --help` for ranges, names and steps.

## Prompts

`muster prompt base` prints the generic Codex base instructions from
`~/code/athenaeum/docs/system-prompt.md`. Pane and seat context belong to
separate developer instructions and are not part of this command.

```console
$ muster prompt base
$ muster prompt seat --slug widget --seat main
$ muster prompt seat --slug widget --seat astra
```

Muster stores this prompt as the base instructions when it creates a new main
Codex thread. Existing threads retain the base instructions with which they
were created. Astra and Sol seats receive the same short base instructions in
place of Codex's model-supplied behavior instructions. Other named seats retain
the model-supplied base.

Muster looks for participant-specific developer instructions beside the project:

```text
~/code/athenaeum/projects/<slug>/system-prompts/main.md
~/code/athenaeum/projects/<slug>/system-prompts/astra.md
~/code/athenaeum/projects/<slug>/system-prompts/sol.md
```

When the corresponding file exists, Muster sends its verbatim contents as that
participant's `developerInstructions` on creation and every resume or nudge. A
cold resume after restarting the shared app-server applies a changed file to an
existing thread. Each participant receives only its own file; absent files are
omitted.

To move an existing main thread onto the current system prompt without losing
its conversation history, stop its Codex TUI and run:

```console
$ muster codex adopt-system-prompt --slug widget
$ muster codex adopt-system-prompt --slug widget --seat astra
$ muster codex adopt-system-prompt --slug widget --seat sol
```

Muster creates a persistent fork, verifies it, preserves the old thread ID in
`sid.previous.json`, and installs the fork as the window's standing thread.

## Collaboration

A persistent collaboration popup opens the standing Codex thread in a private
tmux session rooted in the same window directory. The session can be split as
needed. Closing the popup detaches it; opening it again returns to the running
session.

```console
$ muster collaboration --slug widget
```

## Claude Code

Opus and Fable run as persistent Claude Code participants in private tmux popups. Muster
creates their session IDs automatically, initializes each conversation with
`Ping.`, and resumes it after a process restart.

```console
$ muster claude run --slug widget
$ muster fable run --slug widget
```

Their Muster addresses are `widget-opus` and `widget-fable`.
Opus uses `opus[1m]` with `xhigh` effort. Fable uses the rolling `fable[1m]`
selector with `high` effort.

Existing Claude participants keep their UUIDs and transcripts when adopting the
Opus address. Preview all registrations and mailbox moves, stop Claude/Opus
processes and listeners, and perform the cold conversion:

```console
$ muster claude migrate-address --dry-run > opus-preflight.json
$ muster claude migrate-address > opus-cutover.json
```

The second command requires the processes to be stopped. It moves whole
mailboxes on the same filesystem and refuses destination collisions. Rerun it
while still cold after an interruption; completed moves are left intact.
The preflight reports missing transcripts without creating them. See
`muster claude migrate-address --help` for the complete cutover and recovery
contract. The launcher refuses a remaining legacy tmux session, and mailbox
operations reject retired `-claude` addresses with `-opus` as the replacement.
The command name, `claude` state namespace and `muster-claude` tmux server stay
unchanged.

## Grok Build

Muster records one Grok Build session ID for each window. The first run creates
that conversation automatically, and later process launches resume it in a
persistent tmux popup. `muster grok create --slug widget` can reserve the ID
without starting Grok when needed.

```console
$ muster grok create --slug widget
$ muster grok run --slug widget
```

The participant address is `widget-grok`. Grok can keep a message monitor open
for that address when it should participate in the workspace conversation.

```console
$ muster messages monitor --slug widget-grok
```

## Neon

From tmux, open Antigravity CLI with `Ctrl+A N` or run:

```console
$ muster neon run --slug widget
```

The private session runs `gemini-4-neon-xhigh` from `~/pane/widget` with
`~/code` and Muster's state root added as workspace directories. Muster grants
scoped write permission to the state root so sandboxed message commands can
update inbox cursors. On first launch it sends one `Ping.` to register the conversation UUID in
`neon/widget/sid` under Muster state. Reopening attaches to the running
session or resumes that UUID. If registration fails, see `muster neon run
--help` before retrying. Trust decisions remain with the user.

The address is `widget-neon`. Neon uses `muster messages listen` as a one-shot
background listener, re-arms it before reading after exit zero and never
substitutes `messages monitor` or inbox polling.

## OMP

Each window has independent audit and bench conversations. Prepare the seat's
launch declaration at `~/pane/<slug>/.omp/<seat>/config.json`, then open it:

```console
$ muster omp run --slug widget
$ muster omp run --slug widget --seat bench
```

Omitting `--seat` selects audit. The declarations are JSON OMP overlays, with
an explicit default model, thinking effort and advisor policy. For example:

```json
{
  "modelRoles": {"default": "provider/model:high"},
  "advisor": {"enabled": false}
}
```

Select a model available in the local OMP installation. An enabled advisor also
requires `modelRoles.advisor`. Pin any additional execution policy the seat
relies on; other settings remain inherited. Native `.omp/config.yml` and
`.omp/ssh.json` stay shared. OMP's settings UI does not edit the declarations,
and a changed declaration takes effect after stopping and relaunching the seat.

Transcripts live at `omp/widget/audit/sid.jsonl` and
`omp/widget/bench/sid.jsonl` beneath Muster's state root. Each transcript owns
its sibling `sid/` artifact tree. Private tmux sessions and message addresses
are `widget-audit` and `widget-bench`. These names are reserved from Codex-seat
creation. Separate conversations share the room directory; prepare distinct
worktrees when the work requires them.

Convert an older flat room explicitly while its processes, listeners and
other writers are stopped. First prepare `.omp/audit/config.json` with the
intended audit execution policy:

```console
$ muster omp migrate --slug widget
```

Migration validates the prepared declaration, renames the complete transcript
tree and mailbox, and preserves mail cursors. It never invokes OMP or discovers
configuration, and leaves native project settings untouched even when malformed.
A missing or invalid declaration refuses before any mutation. If interrupted,
keep the room stopped and use
`muster omp migrate --slug widget --recover`. The fixed hidden transaction
directory remains until all parts validate; recovery inspects observed paths
and refuses ambiguous collisions. Run `muster omp migrate --help` for the
recovery cases and cold operating boundary. Historical topic layouts require
a separate reviewed procedure.

OMP state and messages must be local to the same Muster namespace. After
conversion, mailbox commands reject the old `widget-omp` address and name
`widget-audit`, without forwarding. Other rooms can be converted individually
when needed; there is no fleet migration or automatic legacy launch.

## Tests

Run the Zsh suites with:

```sh
zsh test/all.zsh
```

`ZSHCTL=/path/to/zshctl` selects another zshctl installation. The monitor suite can also run alone with `zsh test/monitor.zsh`. It exercises the real parser, dispatch and monitor with Zsh producer and nudge fixtures, checking exact record bytes, serial acceptance, exit status, signal forwarding and child cleanup. It uses jq to capture arguments and records and does not contact a live participant. Ordering is checked through begin/end events rather than clocks from different processes.
