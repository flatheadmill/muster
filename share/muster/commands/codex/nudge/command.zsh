function :help:codex:nudge {
    help=$(<${functions_source[:help:codex:nudge]:A:h}/help.md)
}

function :args:codex:nudge {
    typeset parsed
    parsed=$(args -bx h,help p,probe ,identify ,ready -s s,slug n,seat ,scheduled-thread -- "$@") || return
    eval "$parsed"
}

function :execute:codex:nudge {
    [[ -v o_slug ]] || abend 'fatal: slug is a required argument'
    (( ! $# )) || abend 'fatal: unexpected positional arguments'
    (( o_probe + o_identify + o_ready + ${+o_scheduled_thread} <= 1 )) ||
        abend 'fatal: select only one of --probe, --identify, --ready or --scheduled-thread'
    muster_window_slug "$o_slug"

    typeset seat=${o_seat:-}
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
    codex_session_id_read $sid_file \
        || abend 'fatal: no codex session for slug %s' "$o_slug"
    typeset session_id=$REPLY

    if (( o_identify )); then
        print -r -- "$session_id"
        return
    fi
    [[ ! -v o_scheduled_thread || $o_scheduled_thread == "$session_id" ]] ||
        abend 'fatal: Codex thread changed for %s' "$address"

    codex_daemon_settings $o_slug $address $model $effort
    if (( o_ready )); then
        # A scheduler must not start a daemon with launchd's environment.
        typeset response
        response=$("$(codex_nudge_bin)" --socket "$codex_daemon_socket" \
            --thread "$session_id" --read-thread) || return 1
        jq -er --arg id "$session_id" '
            select(.threadId == $id and (.status.type == "idle" or .status.type == "notLoaded"))
            | .threadId
        ' <<< "$response" || abend 'fatal: Codex thread not ready for %s' "$address"
        return
    fi
    if [[ -v o_scheduled_thread ]]; then
        # The caller has already durably claimed this occurrence. Do not
        # create a second, independently replayable request in the relay.
        "$(codex_nudge_bin)" \
            --socket "$codex_daemon_socket" \
            --thread "$session_id" \
            --resume-config "$codex_daemon_resume_config"
        return
    fi
    if (( o_probe )); then
        codex_app_server_ensure $codex_daemon_socket
        "$(codex_nudge_bin)" \
            --socket "$codex_daemon_socket" \
            --thread "$session_id" \
            --resume-config "$codex_daemon_resume_config" \
            --probe
        return
    fi

    typeset prompt=$(cat)
    [[ -n ${prompt//[[:space:]]/} ]] || abend 'fatal: prompt is empty'

    typeset requests=$codex_daemon_nudge_queue/requests
    typeset responses=$codex_daemon_nudge_queue/responses
    mkdir -p $requests $responses

    zmodload zsh/datetime
    typeset stamp=${EPOCHREALTIME//./-}.$$.${RANDOM}.json
    typeset request=$requests/$stamp
    typeset response=$responses/$stamp
    typeset staged=$(mktemp $requests/.request.XXXXXX) \
        || abend 'fatal: unable to stage Codex nudge'

    jq -cn \
        --arg thread "$session_id" \
        --argjson resumeConfig "$codex_daemon_resume_config" \
        --arg prompt "$prompt" \
        '{ thread: $thread, resumeConfig: $resumeConfig, prompt: $prompt }' \
        > $staged || abend 'fatal: unable to encode Codex nudge'
    mv $staged $request || abend 'fatal: unable to queue Codex nudge'
    staged=

    integer attempt
    for attempt in {1..100}; do
        if [[ -f $response ]]; then
            typeset result=$(<$response)
            rm -f $response
            if [[ $(jq -r '.ok // false' <<< "$result") == true ]]; then
                jq -r '.output // empty' <<< "$result"
                return
            fi
            typeset error=$(jq -r '.error // "Codex nudge failed"' <<< "$result")
            abend '%s' "$error"
        fi
        sleep 0.05
    done

    abend 'fatal: Codex nudge relay did not answer; the nudge remains queued'
}
