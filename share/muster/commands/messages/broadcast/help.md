# desc
Send one message to every primary Codex window.
# opt help
Display help for `muster messages broadcast`.
# opt from -- address
The sender address.
# man
## DESCRIPTION
`muster messages broadcast` reads one message from standard input and delivers
it to every primary Codex window in the inventory from `muster windows --json`.
Named Codex seats and participants in other harnesses are not recipients. When
the sender is itself a primary window, it is excluded from the broadcast.

The sender comes from `--from`, then `MUSTER_SLUG`, then the current directory
when it is beneath `~/pane`. If standard input does not reach EOF within one
minute, the command exits with an example of the required pipeline instead of
waiting indefinitely.

Each delivery uses the ordinary durable message path and wake behavior. The
command continues after an individual failure, reports failed recipients, and
exits nonzero after attempting the complete inventory.

```
print -r -- 'What, if anything, deserves attention?' |
    muster messages broadcast --from adjutant
```

## OPTIONS
> options
