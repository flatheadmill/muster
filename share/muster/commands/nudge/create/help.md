# desc
Schedule an exact prompt for a standing Codex participant.
# opt help
Display help for `muster nudge create`.
# opt name -- name
Unique schedule name, using a Muster address spelling. Required.
# opt slug -- name
Window containing an existing Codex session. Required.
# opt seat -- name
Use a named Codex seat instead of the main thread.
# opt cron -- expression
One quoted five-field expression. Required.
# man
## DESCRIPTION
Read a nonblank UTF-8 prompt from standard input, including trailing newlines.
Record the current thread as a guard against a change of participant. The
first eligible minute is the next minute. Install the shared timer separately
with `muster nudge install`.
## OPTIONS
> options
