function :help:prompt {
    help=$(<${functions_source[:help:prompt]:A:h}/help.md)
}

function :args:prompt {
    eval "$(args -CU -bx h,help -- "$@")"
}

function :execute:prompt {
    delegate "$@"
}
