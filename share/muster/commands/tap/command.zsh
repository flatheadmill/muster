function :help:tap {
    help=$(<${functions_source[:help:tap]:A:h}/help.md)
}

function :args:tap {
    eval "$(args -bx h,help -s s,slug -- "$@")"
}

function :execute:tap {
    [[ -v o_slug ]] || abend 'fatal: --slug is required'
    muster_window_slug "$o_slug"
    typeset message=${1:-}
    [[ -n $message ]] || abend 'fatal: message is required'
    (( $# == 1 )) || abend 'fatal: usage: muster tap --slug <slug> <message>'
    (( ${+commands[terminal-notifier]} )) ||
        abend 'fatal: terminal-notifier is not installed'

    typeset notifier=${commands[terminal-notifier]:A}
    typeset -a notification=(
        "$notifier"
        -message "$message"
        -title "Muster: $o_slug"
        -sound Funk
    )

    if [[ -n ${TMUX:-} ]]; then
        # A Codex command inherits macOS Seatbelt and cannot contact the
        # notification service. The tmux server predates that sandbox, so ask
        # it to execute the notifier. Single-quote every word for its POSIX
        # shell, then escape '#' from tmux format expansion.
        typeset command= word
        for word in "${(@)notification}"; do
            word=${word//\'/\'\\\'\'}
            command+="${command:+ }'$word'"
        done
        command=${command//\#/\#\#}
        tmux run-shell "$command" ||
            abend 'fatal: unable to send desktop notification through tmux'
        return
    fi

    "${(@)notification}" || abend 'fatal: unable to send desktop notification'
}
