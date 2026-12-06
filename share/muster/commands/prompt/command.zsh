function :help:prompt {
    help=$(<${functions_source[:help:prompt]:A:h}/help.md)
}

function :args:prompt {
    eval "$(args -bx h,help -- "$@")"
}

function :execute:prompt {
    (( $# == 0 )) || abend 'fatal: muster prompt takes no arguments'
    muster_prompt
}
