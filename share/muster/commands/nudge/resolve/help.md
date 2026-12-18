# desc
Reconcile an uncertain occurrence after checking its thread.
# opt help
Display help for `muster nudge resolve`.
# opt name -- name
Schedule to reconcile. Required.
# opt minute -- seconds
Exact Unix timestamp reported as pending.minute. Required.
# opt accepted
The thread received the prompt.
# opt missed
Record the occurrence as missed without attempting it again.
# man
## DESCRIPTION
Inspect the pinned thread first. Mark one uncertain minute as accepted
or missed and unblock the schedule. This never resubmits that minute.
Subsequent elapsed minutes are coalesced normally on the next tick.
## OPTIONS
> options
