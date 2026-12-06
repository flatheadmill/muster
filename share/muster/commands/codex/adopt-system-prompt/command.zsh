function :help:codex:adopt-system-prompt {
    help=$(<${functions_source[:help:codex:adopt-system-prompt]:A:h}/help.md)
}

function :args:codex:adopt-system-prompt {
    eval "$(args -bx h,help -s s,slug n,seat -- "$@")"
}

function codex_adopt_system_prompt_require_tui_absent {
    typeset slug=$1 panes line session window command puzzle_slug diagnostic
    panes=$(LC_ALL=C tmux list-panes -a \
        -F '#{session_name}|#{window_name}|#{pane_current_command}|#{@puzzle-slug}' \
        2>&1) || {
        case $panes in
            ("no server running on "*|"error connecting to "*" (No such file or directory)")
                panes= ;;
            (*) abend 'fatal: cannot inspect tmux panes: %s' "$panes" ;;
        esac
    }
    for line in ${(f)panes}; do
        session=${line%%|*}
        line=${line#*|}
        window=${line%%|*}
        line=${line#*|}
        command=${line%%|*}
        puzzle_slug=${line#*|}
        if [[ $command == codex && ($puzzle_slug == $slug || $window == $slug) ]]; then
            abend 'fatal: stop the Codex TUI for %s before adopting its system prompt' "$slug"
        fi
    done
    diagnostic=$(env -u TMUX LC_ALL=C tmux -L muster-collaboration \
        has-session -t "=$slug" 2>&1) &&
        abend 'fatal: stop the collaboration session for %s before adopting its system prompt' "$slug"
    case $diagnostic in
        ("can't find session: "*|"no server running on "*|"error connecting to "*" (No such file or directory)") ;;
        (*) abend 'fatal: cannot inspect collaboration session for %s: %s' "$slug" "$diagnostic" ;;
    esac
}

function codex_adopt_system_prompt_require_no_nudge {
    typeset thread=$1 participant=$2 request request_thread
    muster_state_root
    for request in $REPLY/codex/nudges/{requests,processing}/*(N.); do
        request_thread=$(jq -r '.thread // empty' $request 2>/dev/null)
        [[ $request_thread != $thread ]] ||
            abend 'fatal: a Codex nudge is still queued for %s' "$participant"
    done
}

function codex_adopt_system_prompt_require_idle {
    typeset thread=$1 participant=$2 response thread_status
    response=$("$(codex_nudge_bin)" \
        --socket "$codex_daemon_socket" \
        --thread "$thread" \
        --read-thread) || abend 'fatal: unable to inspect Codex thread for %s' "$participant"
    thread_status=$(jq -er '.status.type' <<< "$response" 2>/dev/null) \
        || abend 'fatal: Codex returned no thread status for %s' "$participant"
    [[ $thread_status == idle || $thread_status == notLoaded ]] \
        || abend 'fatal: Codex thread for %s is not idle: %s' "$participant" "$thread_status"
}

function codex_adopt_system_prompt_require_seat_absent {
    typeset address=$1 diagnostic
    diagnostic=$(env -u TMUX LC_ALL=C tmux -L muster-codex \
        has-session -t "=$address" 2>&1) &&
        abend 'fatal: stop the Codex popup for %s before adopting its system prompt' "$address"
    case $diagnostic in
        ("can't find session: "*|"no server running on "*|"error connecting to "*" (No such file or directory)") ;;
        (*) abend 'fatal: cannot inspect Codex popup for %s: %s' "$address" "$diagnostic" ;;
    esac
}

function :execute:codex:adopt-system-prompt {
    [[ -v o_slug ]] || abend 'fatal: --slug is required'
    [[ $# -eq 0 ]] || abend 'fatal: unexpected positional arguments'
    muster_window_slug "$o_slug"

    typeset address=$o_slug model= effort=
    if [[ -v o_seat ]]; then
        muster_window_slug "$o_seat"
        codex_seat_settings "$o_slug" "$o_seat"
        address=$codex_seat_address
        model=$codex_seat_model
        effort=$codex_seat_effort
        codex_session_file "$o_slug" "$o_seat"
    else
        codex_session_file "$o_slug"
    fi
    typeset sid_file=$REPLY
    [[ -f $sid_file && ! -L $sid_file ]] \
        || abend 'fatal: Codex session must be an ordinary file: %s' "$sid_file"
    codex_session_id_read "$sid_file"
    typeset old_thread=$REPLY

    if [[ -v o_seat ]]; then
        codex_adopt_system_prompt_require_seat_absent "$address"
    else
        codex_adopt_system_prompt_require_tui_absent "$o_slug"
    fi
    codex_adopt_system_prompt_require_no_nudge "$old_thread" "$address"
    codex_daemon_settings "$o_slug" "$address" "$model" "$effort"
    codex_app_server_ensure "$codex_daemon_socket"
    codex_adopt_system_prompt_require_idle "$old_thread" "$address"

    codex_system_prompt "$o_slug" "${sid_file:h}"
    typeset prompt_file=$REPLY
    codex_daemon_resume_config=$(jq -c --rawfile prompt "$prompt_file" \
        '. + {baseInstructions: $prompt}' <<< "$codex_daemon_resume_config") \
        || abend 'fatal: unable to encode system prompt'

    typeset response new_thread
    response=$("$(codex_nudge_bin)" \
        --socket "$codex_daemon_socket" \
        --thread "$old_thread" \
        --fork-thread \
        --resume-config "$codex_daemon_resume_config") \
        || abend 'fatal: unable to fork Codex thread for %s' "$address"
    new_thread=$(jq -er '.threadId | strings | select(length > 0)' <<< "$response" 2>/dev/null) \
        || abend 'fatal: Codex returned no forked thread id for %s' "$address"
    [[ $new_thread != $old_thread ]] \
        || abend 'fatal: Codex fork retained the old thread id for %s' "$address"

    codex_adopt_system_prompt_require_no_nudge "$old_thread" "$address"
    codex_adopt_system_prompt_require_idle "$old_thread" "$address"
    codex_adopt_system_prompt_require_idle "$new_thread" "$address"

    typeset directory=${sid_file:h}
    typeset previous=$directory/sid.previous.json
    typeset staged_previous= staged_sid=
    {
        staged_previous=$(mktemp $directory/.sid.previous.json.XXXXXX) \
            || abend 'fatal: unable to stage previous Codex session id for %s' "$address"
        jq -Rn --arg sid "$old_thread" '$sid' > "$staged_previous" \
            || abend 'fatal: unable to encode previous Codex session id for %s' "$address"
        chmod 600 "$staged_previous" \
            || abend 'fatal: unable to protect previous Codex session id for %s' "$address"

        staged_sid=$(mktemp $directory/.sid.json.XXXXXX) \
            || abend 'fatal: unable to stage adopted Codex session id for %s' "$address"
        jq -Rn --arg sid "$new_thread" '$sid' > "$staged_sid" \
            || abend 'fatal: unable to encode adopted Codex session id for %s' "$address"
        chmod 600 "$staged_sid" \
            || abend 'fatal: unable to protect adopted Codex session id for %s' "$address"

        mv "$staged_previous" "$previous" \
            || abend 'fatal: unable to preserve previous Codex session id for %s' "$address"
        staged_previous=
        mv "$staged_sid" "$sid_file" \
            || abend 'fatal: unable to install adopted Codex session id for %s' "$address"
        staged_sid=
    } always {
        [[ -z $staged_previous ]] || rm -f "$staged_previous"
        [[ -z $staged_sid ]] || rm -f "$staged_sid"
    }

    print -r -- "Adopted the current system prompt for $address: $old_thread -> $new_thread"
    print -r -- "Previous thread preserved in $previous"
}
