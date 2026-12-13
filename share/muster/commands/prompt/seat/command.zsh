function :help:prompt:seat {
    help=$(<${functions_source[:help:prompt:seat]:A:h}/help.md)
}

function :args:prompt:seat {
    eval "$(args -bx h,help -s s,slug n,seat -- "$@")"
}

function :execute:prompt:seat {
    [[ -v o_slug ]] || abend 'fatal: --slug is required'
    [[ -v o_seat ]] || abend 'fatal: --seat is required'
    (( $# == 0 )) ||
        abend 'fatal: usage: muster prompt seat --slug <slug> --seat <seat>'
    muster_window_slug "$o_slug"
    muster_window_slug "$o_seat"

    typeset prompt=$HOME/code/athenaeum/projects/$o_slug/system-prompts/$o_seat.md
    [[ -e $prompt || -L $prompt ]] || return 1
    [[ -f $prompt && ! -L $prompt && -r $prompt ]] ||
        abend 'fatal: seat prompt must be an ordinary readable file: %s' "$prompt"
    cat "$prompt"
}
