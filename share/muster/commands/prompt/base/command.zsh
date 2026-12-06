function :help:prompt:base {
    help=$(<${functions_source[:help:prompt:base]:A:h}/help.md)
}

function :args:prompt:base {
    eval "$(args -bx h,help -- "$@")"
}

function :execute:prompt:base {
    (( $# == 0 )) || abend 'fatal: muster prompt base takes no arguments'
    muster_prompt
}
