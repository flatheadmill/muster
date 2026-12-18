# desc
Install the shared calendar-minute LaunchAgent on macOS.
# opt help
Display help for `muster nudge install`.
# man
## DESCRIPTION
Run once as the logged-in user. Load one timer for all schedules in this
Muster state root. It invokes `muster nudge tick` on login and each minute.
Reinstalling the same timer is safe. A different existing plist is not replaced.
See the heartbeat timestamp and errors.log under the nudge state directory.
## OPTIONS
> options
