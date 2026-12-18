function :help:nudge:remove {
    help=$(<${functions_source[:help:nudge:remove]:A:h}/help.md)
}

function :args:nudge:remove {
    typeset parsed
    parsed=$(args -bx h,help -s ,name -- "$@") || return
    eval "$parsed"
}

function :execute:nudge:remove {
    (( ! $# )) || abend 'fatal: unexpected positional arguments'
    typeset nudge_home nudge_file nudge_fd
    muster_nudge_home
    muster_nudge_file "${o_name:-}"
    muster_nudge_lock || return
    muster_omp_file "$nudge_file"
    rm -- "$nudge_file"
}
