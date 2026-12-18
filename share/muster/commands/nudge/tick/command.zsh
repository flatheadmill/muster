function :help:nudge:tick {
    help=$(<${functions_source[:help:nudge:tick]:A:h}/help.md)
}

function :args:nudge:tick {
    typeset parsed
    parsed=$(args -bx h,help -- "$@") || return
    eval "$parsed"
}

# launchd wakes us, not the participant. Walk actual minutes, not nominal
# local times: a spring gap has no instants and a repeated hour has two.
function muster_nudge_scan {
    typeset -a parts
    typeset local_time
    integer instant dom dow missed=0 first=0 last=0
    # Bound work after a long absence. Keep the latest candidate but never
    # submit it until the scan reaches now, even across multiple ticks.
    integer through=$(( cursor + 7 * 24 * 3600 ))
    (( through <= now )) || through=$now
    for (( instant = cursor + 60; instant <= through; instant += 60 )); do
        strftime -s local_time '%-M %-H %-d %-m %w' "$instant" ||
            abend 'fatal: cannot convert minute %s' "$instant"
        parts=( ${=local_time} )
        (( ${cron_minute[(Ie)$parts[1]]} && ${cron_hour[(Ie)$parts[2]]} &&
           ${cron_month[(Ie)$parts[4]]} )) || continue
        dom=${cron_day_of_month[(Ie)$parts[3]]}
        dow=${cron_weekday[(Ie)$parts[5]]}
        if [[ $cron_day_match == and ]]; then
            (( dom && dow )) || continue
        else
            (( dom || dow )) || continue
        fi
        if (( due )); then
            (( missed )) || first=$due
            last=$due
            (( ++missed ))
        fi
        due=$instant
    done
    muster_nudge_write --argjson through "$through" --argjson due "$due" \
        --argjson missed "$missed" --argjson first "$first" --argjson last "$last" '
        .cursor = $through |
        if $missed > 0 then
            .coalesced += $missed |
            .last_coalesced = {count:$missed, first:$first, last:$last}
        else . end |
        if $due > 0 then .pending = {minute:$due, state:"waiting"} else . end
    ' "$nudge_file"
    cursor=$through
}

function muster_nudge_deliver {
    typeset -a command=( "${zshctl[argzero]:A}" codex nudge "${(@)nudge_target}" )
    typeset thread input receipt turn
    thread=$("${(@)command}" --ready) ||
        abend 'fatal: nudge %s waiting for Codex' "${nudge_file:t:r}"
    [[ $thread == "$nudge_thread" ]] ||
        abend 'fatal: nudge %s waiting: Codex thread changed' "${nudge_file:t:r}"

    input=$(mktemp "$nudge_home/.prompt.XXXXXX") || return
    {
        jq -je .prompt "$nudge_file" > "$input" || return
        # No transaction covers turn/start and our file. Fail closed even
        # on SIGKILL between the claim and writing the accepted turn id.
        muster_nudge_write '.pending.state = "uncertain"' "$nudge_file"
        receipt=$("${(@)command}" --scheduled-thread "$thread" < "$input") &&
            turn=$(jq -ers --arg thread "$thread" '
                select(length == 1) | .[0] | select(.threadId == $thread)
                | .turnId | strings | select(test("\\S"))
            ' <<< "$receipt") ||
            abend 'fatal: nudge %s minute %s uncertain; check the thread before resolving' \
                "${nudge_file:t:r}" "$due"
        muster_nudge_write --arg turn "$turn" --argjson now "$now" '
            .last = {minute:.pending.minute, state:"accepted", turn:$turn, at:$now}
            | .pending = null
        ' "$nudge_file"
    } always {
        rm -f -- "$input"
    }
}

function muster_nudge_tick {
    typeset nudge_file=$1 nudge_fd nudge_thread nudge_cron pending
    typeset -a nudge_target cron_minute cron_hour cron_day_of_month cron_month cron_weekday
    typeset cron_day_match
    integer due cursor
    muster_nudge_lock || return
    muster_nudge_read
    if [[ $pending == uncertain ]]; then
        abend 'fatal: nudge %s minute %s uncertain; check the thread before resolving' \
            "${nudge_file:t:r}" "$due"
    fi
    muster_nudge_cron_parse "$nudge_cron"
    if (( cursor < now )); then
        muster_nudge_scan
    fi
    (( cursor == now && due )) || return 0
    muster_nudge_deliver
}

function :execute:nudge:tick {
    (( ! $# )) || abend 'fatal: unexpected positional arguments'
    typeset nudge_home file REPLY
    muster_nudge_home
    muster_nudge_now || return
    integer now=$REPLY failed=0
    ! muster_omp_exists "$nudge_home/heartbeat" || muster_omp_file "$nudge_home/heartbeat"
    touch "$nudge_home/heartbeat" || return
    for file in "$nudge_home"/*.json(N); do
        # abend in one bad schedule must not starve the other participants.
        ( muster_nudge_tick "$file" ) || failed=1
    done
    return $failed
}
