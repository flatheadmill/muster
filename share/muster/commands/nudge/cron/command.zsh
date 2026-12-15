function :help:nudge:cron {
    help=$(<${functions_source[:help:nudge:cron]:A:h}/help.md)
}

function :args:nudge:cron {
    # A negative minute is a bad field in the quoted expression, not a flag.
    if [[ ${1:-} == -*[[:blank:]]* ]]; then
        set -- -- "$@"
    fi
    typeset parsed
    parsed=$(args -bx h,help -- "$@") || return
    eval "$parsed"
}

function :execute:nudge:cron {
    (( $# == 1 )) || abend 'fatal: usage: muster nudge cron <quoted-expression>'
    typeset -a cron_minute cron_hour cron_day_of_month cron_month cron_weekday
    typeset cron_day_match
    muster_nudge_cron_parse "$1"
    jq -cn \
        --argjson minute "[${(j:,:)cron_minute}]" \
        --argjson hour "[${(j:,:)cron_hour}]" \
        --argjson day_of_month "[${(j:,:)cron_day_of_month}]" \
        --argjson month "[${(j:,:)cron_month}]" \
        --argjson weekday "[${(j:,:)cron_weekday}]" \
        --arg day_match "$cron_day_match" \
        '$ARGS.named'
}
