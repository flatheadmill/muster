function :help:neon {
    help=$(<${functions_source[:help:neon]:A:h}/help.md)
}

function :args:neon {
    eval "$(args -CU -bx h,help -- "$@")"
}

function :execute:neon {
    delegate "$@"
}
