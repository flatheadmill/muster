function :help:nudge:resolve {
    help=$(<${functions_source[:help:nudge:resolve]:A:h}/help.md)
}

function :args:nudge:resolve {
    typeset parsed
    parsed=$(args -bx h,help ,accepted ,missed -s ,name ,minute -- "$@") || return
    eval "$parsed"
}

function :execute:nudge:resolve {
    (( ! $# && o_accepted + o_missed == 1 )) ||
        abend 'fatal: specify exactly one of --accepted or --missed'
    typeset nudge_home nudge_file nudge_fd nudge_thread nudge_cron pending
    typeset -a nudge_target
    integer due cursor
    muster_nudge_home
    muster_nudge_file "${o_name:-}"
    muster_nudge_lock || return
    muster_nudge_read
    [[ $pending == uncertain && ${o_minute:-} == "$due" ]] ||
        abend 'fatal: --minute must match the uncertain occurrence'
    typeset outcome=missed
    (( ! o_accepted )) || outcome=accepted
    muster_nudge_write --arg outcome "$outcome" '
        .resolution = {minute:.pending.minute, state:$outcome}
        | .pending = null
    ' "$nudge_file"
}
