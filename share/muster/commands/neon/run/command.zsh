function :help:neon:run {
    help=$(<${functions_source[:help:neon:run]:A:h}/help.md)
}

function :args:neon:run {
    eval "$(args -bx h,help -s s,slug -- "$@")"
}

function :execute:neon:run {
    [[ -v o_slug ]] || abend 'fatal: --slug is required'
    [[ $# -eq 0 ]] || abend 'fatal: usage: muster neon run --slug <slug>'
    [[ -n ${TMUX:-} ]] || abend 'fatal: muster neon run must run inside tmux'
    muster_window_slug $o_slug

    typeset dir=$HOME/pane/$o_slug address=${o_slug}-neon server=muster-neon
    [[ -d $dir ]] || abend 'fatal: no window directory at %s' "$dir"
    muster_state_root
    typeset state=${REPLY:a}
    if muster_omp_exists $state/codex/$o_slug/seats/neon || muster_codex_address_resolve $address; then
        abend 'fatal: Neon address is owned by a Codex seat: %s' "$address"
    fi
    typeset client=$(tmux display-message -p '#{client_name}')
    [[ -n $client ]] || abend 'fatal: cannot find the current tmux client'

    if ! muster_private_tmux_session_exists $server $address Neon; then
        typeset agy_bin=${commands[agy]:-}
        [[ -n $agy_bin ]] || abend 'fatal: agy is not installed'
        typeset script=${functions_source[:execute:neon:run]:A:h}/session.zsh
        # Only the winning new-session starts the bootstrap, never the popup.
        muster_private_tmux_new_session -L $server new-session -d \
            -s $address \
            -c ${dir:A} \
            -e "MUSTER_WINDOW_SLUG=$o_slug" \
            -e "MUSTER_SLUG=$address" \
            ${commands[zsh]} -f $script $agy_bin $state \
            || muster_private_tmux_session_exists $server $address Neon \
            || abend 'fatal: cannot launch Neon for %s' "$address"
    fi

    env -u TMUX tmux -L $server set-option -g prefix C-a
    env -u TMUX tmux -L $server unbind-key C-b 2>/dev/null
    env -u TMUX tmux -L $server bind-key C-a send-prefix
    env -u TMUX tmux -L $server set-option -g status off
    typeset foreground background
    if muster_tmux_terminal_color MUSTER_TERMINAL_FOREGROUND; then
        foreground=$REPLY
        if muster_tmux_terminal_color MUSTER_TERMINAL_BACKGROUND; then
            background=$REPLY
            env -u TMUX tmux -L $server set-option -gw window-style \
                "fg=$foreground,bg=$background"
        fi
    fi
    tmux display-popup -c $client -B -E -w 100% -h 100% \
        "env -u TMUX tmux -L ${(q)server} attach-session -d -t '=$address'"
}
