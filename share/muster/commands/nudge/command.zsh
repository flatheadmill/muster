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

function muster_nudge_home {
    umask 077
    muster_state_root
    nudge_home=$REPLY/nudge
    muster_omp_directory "$nudge_home"
    mkdir -p -- "$nudge_home" || abend 'fatal: cannot create %s' "$nudge_home"
}

function muster_nudge_file {
    [[ -n ${1:-} ]] || abend 'fatal: --name is required'
    muster_address "$1"
    nudge_file=$nudge_home/$1.json
}

# Hold this in the process that actually changes the record, including across
# the delivery attempt. A competing tick can safely leave the work for later.
function muster_nudge_lock {
    zmodload zsh/system || return
    typeset lock=$nudge_home/.lock
    ! muster_omp_exists "$lock" || muster_omp_file "$lock"
    : >> "$lock" && zsystem flock -t 0 -f nudge_fd "$lock" ||
        abend 'fatal: cannot lock nudge state: %s' "$lock"
}

function muster_nudge_now {
    zmodload zsh/datetime || return
    REPLY=$(( EPOCHSECONDS / 60 * 60 ))
}

# A record and its delivery state move together. Never truncate the old copy,
# even when writing the receipt after an external side effect.
function muster_nudge_write {
    typeset staged
    staged=$(mktemp "$nudge_home/.nudge.XXXXXX") ||
        abend 'fatal: cannot stage %s' "$nudge_file"
    {
        jq -ce "$@" > "$staged" && mv -f -- "$staged" "$nudge_file" ||
            abend 'fatal: cannot write %s' "$nudge_file"
        staged=
    } always {
        [[ -z $staged ]] || rm -f -- "$staged"
    }
}

# Keep prompt text out of argv. Decode only the small fields the scheduler
# needs; in particular never treat malformed state as an unclaimed minute.
function muster_nudge_read {
    muster_omp_file "$nudge_file"
    typeset metadata
    metadata=$(jq -ers --arg name "${nudge_file:t:r}" '
        def minute: type == "number" and . >= 0 and . < 1e12 and . % 60 == 0 and . == floor;
        def token: type == "string" and length > 0 and (test("[[:cntrl:]]") | not);
        select(length == 1) | .[0] |
        select(.version == 1 and .name == $name and (.slug | token) and
            has("seat") and (.seat == null or (.seat | token and . != "-")) and (.thread | token) and
            (.cron | type == "string" and (test("[\r\n\u0000]") | not)) and
            (.prompt | type == "string" and test("\\S")) and
            (.cursor | minute) and has("last") and
            (.last == null or ((.last.minute | minute) and .last.minute <= .cursor)) and
            (.coalesced | type == "number" and . >= 0 and . == floor) and
            has("pending") and (.pending == null or
                ((.pending.minute | minute and . > 0) and .pending.minute <= .cursor and
                 .pending.minute > (.last.minute // 0) and
                 .pending.minute > (.resolution.minute // 0) and
                 (.pending.state == "waiting" or .pending.state == "uncertain")))) |
        .slug, (.seat // "-"), .thread, .cron, .cursor,
        (.pending.minute // 0), (.pending.state // "none")
    ' "$nudge_file") || abend 'fatal: invalid nudge record: %s' "$nudge_file"
    typeset -a fields=( "${(@f)metadata}" )
    (( ${#fields} == 7 )) || abend 'fatal: invalid nudge record: %s' "$nudge_file"
    muster_window_slug "$fields[1]"
    nudge_target=( --slug "$fields[1]" )
    if [[ $fields[2] != - ]]; then
        muster_window_slug "$fields[2]"
        nudge_target+=( --seat "$fields[2]" )
    fi
    nudge_thread=$fields[3]
    nudge_cron=$fields[4]
    cursor=$fields[5]
    due=$fields[6]
    pending=$fields[7]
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
