# desc
Parse a five-field cron expression and print JSON.
# opt help
Display help for `muster nudge cron`.
# man
## SYNOPSIS
```synopsis
<expression>
```

```synopsis
[-h | --help]
```

## DESCRIPTION
Pass one quoted expression with five fields separated by spaces or tabs:
minute (0-59), hour (0-23), day of month (1-31), month (1-12) and weekday
(0-7). Sunday is 0 or 7. Month and weekday also accept three-letter English
names, ignoring case, with Sun equal to 0. Numbers are decimal.

Each field accepts a value, an inclusive ascending range, a wildcard (`*`),
or a comma-separated list of these. Append a positive step to a wildcard
or range, as in `*/15` or `9-17/2`. Steps start at the first value and
stop at the end of that field or range. They do not carry into the next
hour or day.

## OUTPUT
One JSON object contains five sorted arrays of distinct integers:
`minute`, `hour`, `day\_of\_month`, `month` and `weekday`. A wildcard expands
to the full domain. Sunday becomes 0 after ranges and steps are expanded.
Minute, hour and month must all match.

`day\_match` tells how to combine the two day fields. If either starts
with `*`, both must match (`and`). Otherwise either may match (`or`).
The spelling matters: `*/2` and `1-31/2` both select odd dates, but paired
with Monday the first means odd Mondays and the second means odd dates
or any Monday.

Parsing checks field values, not whether a matching date exists. It installs
no schedule and sends no prompt.

## EXAMPLES
```console
$ muster nudge cron '30 9 * * 1-5'
$ muster nudge cron '0 8 1,15 1 5-7'
{"minute":[0],"hour":[8],"day_of_month":[1,15],"month":[1],"weekday":[0,5,6],"day_match":"or"}
```
## OPTIONS
> options
