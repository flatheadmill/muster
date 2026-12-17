# desc
Send a desktop notification.
# opt help
Display help for `muster tap`.
# opt slug
Set the window slug shown in the notification title.
# man
## SYNOPSIS
```synopsis
<message>
--slug <slug>
[-h | --help]
```

## DESCRIPTION
`muster tap` sends a desktop notification with the given message and an audible
signal. The notification title identifies the window that sent it.

Inside tmux, Muster asks the existing tmux server to run `terminal-notifier`.
This keeps the ordinary command usable from a sandboxed Codex turn without an
approval or escalation: the long-running tmux server owns notification
delivery. Outside tmux, Muster invokes `terminal-notifier` directly.

```
muster tap --slug patina 'Review requested.'
```
## OPTIONS
> options
