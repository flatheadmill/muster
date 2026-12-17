function :help:nudge:show {
    help=$(<${functions_source[:help:nudge:show]:A:h}/help.md)
}

function :args:nudge:show {
    typeset parsed
    parsed=$(args -bx h,help -s ,name -- "$@") || return
    eval "$parsed"
}

function :execute:nudge:show {
    (( ! $# )) || abend 'fatal: unexpected positional arguments'
    typeset nudge_home nudge_file
    muster_nudge_home
    muster_nudge_file "${o_name:-}"
    muster_omp_file "$nudge_file"
    jq -e . "$nudge_file"
}
