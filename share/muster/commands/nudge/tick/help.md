# desc
Check scheduled minutes and submit at most one turn per schedule.
# opt help
Display help for `muster nudge tick`.
# man
## DESCRIPTION
The shared timer invokes this command. It can start real turns. Evaluate
elapsed minutes in local time, coalescing earlier matches into the latest
one due. A long absence is scanned in weekly chunks before submitting.
An unavailable or busy thread leaves its latest minute waiting. An ambiguous
submission blocks that schedule until explicitly resolved or removed.
## OPTIONS
> options
