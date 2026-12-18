function :help:nudge:list {
    help=$(<${functions_source[:help:nudge:list]:A:h}/help.md)
}

function :args:nudge:list {
    typeset parsed
    parsed=$(args -bx h,help -- "$@") || return
    eval "$parsed"
}

function :execute:nudge:list {
    (( ! $# )) || abend 'fatal: unexpected positional arguments'
    typeset nudge_home file
    muster_nudge_home
    typeset -a files=( "$nudge_home"/*.json(N) )
    for file in "${(@)files}"; do
        muster_omp_file "$file"
    done
    jq -s 'map(del(.prompt))' "${(@)files}" </dev/null
}
