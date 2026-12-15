function :help:nudge {
    help=$(<${functions_source[:help:nudge]:A:h}/help.md)
}

function :args:nudge {
    typeset parsed
    parsed=$(args -CU -bx h,help -- "$@") || return
    eval "$parsed"
}

function :execute:nudge {
    delegate "$@"
}

# The field parser supplies the domain, optional names and diagnostic context.
# Only validated, bounded decimal strings may enter shell arithmetic.
function muster_nudge_cron_value {
    typeset value=$1
    if [[ $value == [0-9]## ]]; then
        value=${value##0#}
        value=${value:-0}
        if (( ${#value} <= 2 && value >= low && value <= high )); then
            REPLY=$value
            return
        fi
    elif [[ $value == [A-Za-z][A-Za-z][A-Za-z] ]]; then
        value=${(L)value}
        integer index=${names[(Ie)$value]}
        if (( index )); then
            REPLY=$(( low + index - 1 ))
            return
        fi
    fi
    abend 'fatal: invalid cron %s token "%s": expected a value in %d-%d' \
        "$field" "$token" $low $high
}

function muster_nudge_cron_field {
    typeset field=$1 input=$2 token span stride REPLY
    integer low=$3 high=$4 first last step value
    shift 4
    typeset -a names=( "$@" )
    typeset -A seen=()

    # Quoted (@s) preserves empty list members, including a trailing comma.
    for token in "${(@s:,:)input}"; do
        [[ -n $token ]] || abend 'fatal: empty cron %s list member in "%s"' "$field" "$input"
        span=${token%%/*}
        step=1
        if [[ $token == */* ]]; then
            stride=${token#*/}
            [[ $stride == [0-9]## && $stride != 0## ]] ||
                abend 'fatal: invalid cron %s step in "%s": expected a positive integer' "$field" "$token"
            stride=${stride##0#}
            # A step wider than the entire domain selects only the first
            # value. Never convert an arbitrarily long numeral to an integer.
            if (( ${#stride} > 2 )); then
                step=$(( high - low + 1 ))
            else
                step=$stride
            fi
        fi

        case $span in
            ('*')
                first=$low
                last=$high
                ;;
            (*-*)
                muster_nudge_cron_value "${span%%-*}"
                first=$REPLY
                muster_nudge_cron_value "${span#*-}"
                last=$REPLY
                (( first <= last )) ||
                    abend 'fatal: reversed cron %s range in "%s"' "$field" "$token"
                ;;
            (*)
                [[ $span == $token ]] ||
                    abend 'fatal: invalid cron %s token "%s": only * and ranges take a step' "$field" "$token"
                muster_nudge_cron_value "$span"
                first=$REPLY
                last=$REPLY
                ;;
        esac

        for (( value = first; value <= last; value += step )); do
            seen[$value]=1
        done
    done

    # Expand first: 5-7 and 1-7/2 both include Sunday at the upper end.
    if [[ $field == weekday && -v 'seen[7]' ]]; then
        seen[0]=1
        unset 'seen[7]'
    fi
    reply=( ${(onk)seen} )
}

# Callers declare five local arrays cron_minute, cron_hour, cron_day_of_month,
# cron_month and cron_weekday, and a scalar cron_day_match. On success the
# arrays contain ascending distinct integers; on failure abend names the field.
function muster_nudge_cron_parse {
    emulate -L zsh
    setopt extendedglob
    typeset IFS=$' \t'
    typeset -a fields=( ${=1} ) reply minute hour day_of_month month weekday
    (( ${#fields} == 5 )) ||
        abend 'fatal: expected five cron fields in one quoted expression, got %d: "%s"' \
            ${#fields} "$1"

    muster_nudge_cron_field minute "$fields[1]" 0 59
    minute=( "$reply[@]" )
    muster_nudge_cron_field hour "$fields[2]" 0 23
    hour=( "$reply[@]" )
    muster_nudge_cron_field day-of-month "$fields[3]" 1 31
    day_of_month=( "$reply[@]" )
    muster_nudge_cron_field month "$fields[4]" 1 12 jan feb mar apr may jun jul aug sep oct nov dec
    month=( "$reply[@]" )
    muster_nudge_cron_field weekday "$fields[5]" 0 7 sun mon tue wed thu fri sat
    weekday=( "$reply[@]" )

    # Cron's two day fields do not have one fixed relationship. When both are
    # restricted, a date matches either field: `1 * Mon` means the first of
    # the month or every Monday. If either field begins with `*`, both fields
    # must match, so `*/2 * Mon` means odd Mondays.
    #
    # This is a property of the original spelling, not the expanded values.
    # `*/2` and `1-31/2` produce the same odd-numbered array, but the latter
    # means odd dates or every Monday. Preserve the operator separately because
    # no later emitter can recover it from the five normalized arrays.
    if [[ $fields[3] == '*'* || $fields[5] == '*'* ]]; then
        cron_day_match=and
    else
        cron_day_match=or
    fi
    cron_minute=( "$minute[@]" )
    cron_hour=( "$hour[@]" )
    cron_day_of_month=( "$day_of_month[@]" )
    cron_month=( "$month[@]" )
    cron_weekday=( "$weekday[@]" )
}
