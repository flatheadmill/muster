# desc
Work with schedules for nudging a standing participant.
# opt help
Display help for `muster nudge`.
# man
## DESCRIPTION
Install one timer with `muster nudge install` on macOS. Pipe the exact prompt
to `muster nudge create` with a name, existing Codex destination and quoted
cron expression. Use `muster nudge cron` to check the expression without
changing state. For an immediate prompt see `muster codex nudge`.

On wake or login the timer checks elapsed minutes. Only the latest matching
minute is submitted; earlier matches are counted as coalesced. A busy or
unavailable thread waits. An uncertain submission stops that schedule until
you inspect the thread and resolve the occurrence or remove the schedule.
## EXAMPLES
```console
$ muster nudge install
$ muster nudge create --name review --slug widget --cron '30 9 * * Mon-Fri' < prompt.txt
$ muster nudge list
$ muster nudge show --name review
$ muster nudge remove --name review
```
## OPTIONS
> options
## COMMANDS
> commands
