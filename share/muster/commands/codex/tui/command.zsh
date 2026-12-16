function :help:codex:tui {
    help=$(<${functions_source[:help:codex:tui]:A:h}/help.md)
}

function :args:codex:tui {
    eval "$(args -bx h,help -s s,slug n,seat -- "$@")"
}

function :execute:codex:tui {
    [[ -v o_slug ]] || abend 'fatal: slug is a required argument'
    muster_window_slug $o_slug

    typeset seat=${o_seat:-}
    typeset pane_dir=~/pane/$o_slug
    if [[ ! -d $pane_dir ]]; then
        [[ -z $seat ]] \
            || abend 'fatal: no window directory at %s; open the main Codex participant before opening a seat' "$pane_dir"
        mkdir -p -- $pane_dir \
            || abend 'fatal: unable to create window directory: %s' "$pane_dir"
    fi
    builtin cd -- "$pane_dir" \
        || abend 'fatal: unable to enter window directory: %s' "$pane_dir"

    typeset address=$o_slug
    typeset model= effort=
    if [[ -n $seat ]]; then
        codex_seat_settings $o_slug $seat
        address=$codex_seat_address
        model=$codex_seat_model
        effort=$codex_seat_effort
    fi

    codex_session_file $o_slug $seat
    typeset sid_file=$REPLY
    typeset -a codex_args=( "$@" )
    export MUSTER_WINDOW_SLUG=$o_slug
    export MUSTER_SLUG=$address

    codex_daemon_settings $o_slug $address $model $effort
    codex_pane_configure $o_slug

    typeset session_id
    if codex_session_id_read $sid_file; then
        session_id=$REPLY
    elif [[ -n $seat ]]; then
        abend 'fatal: Codex seat has no session: %s' "$address"
    else
        codex_session_start $o_slug $sid_file $address $model $effort
        codex_session_id_read $sid_file
        session_id=$REPLY
    fi

    muster_ssh_socket
    [[ -z $REPLY ]] || export SSH_AUTH_SOCK=$REPLY
    typeset -a nudge_args=( --slug $o_slug --probe )
    [[ -z $seat ]] || nudge_args+=( --seat $seat )
    "${zshctl[argzero]:A}" codex nudge "${(@)nudge_args}" >/dev/null \
        || abend 'fatal: unable to configure daemon-backed Codex session'

    # A turn may have been accepted immediately before shutdown, without
    # reading its inbox. The mailbox cursor is the evidence on return.
    typeset -a mailbox_prompt=()
    typeset timeout_command
    integer peek_status=2
    if timeout_command=$(muster_timeout_command && print -r -- "$REPLY"); then
        "$timeout_command" -k 1s 3s "${zshctl[argzero]:A}" messages peek --slug "$address" </dev/null
        peek_status=$?
    fi
    case $peek_status in
        (0) muster_mailbox_prompt "$address"; mailbox_prompt=( "$REPLY" ) ;;
        (1) ;; # Empty mailbox.
        (124|137) print -u2 -- "warning: mailbox check for $address timed out. Opening Codex." ;;
        (*) print -u2 -- "warning: could not check mailbox for $address. Opening Codex." ;;
    esac

    exec codex resume --remote "unix://$codex_daemon_socket" \
        "${(@)codex_daemon_cli_args}" "${(@)codex_args}" "$session_id" "${(@)mailbox_prompt}"
}
