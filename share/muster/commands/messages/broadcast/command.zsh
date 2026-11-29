function :help:messages:broadcast {
    help=$(<${functions_source[:help:messages:broadcast]:A:h}/help.md)
}

function :args:messages:broadcast {
    eval "$(args -bx h,help -s f,from -- "$@")"
}

function :execute:messages:broadcast {
    emulate -L zsh

    [[ $# -eq 0 ]] || abend 'fatal: usage: muster messages broadcast [--from address]'

    typeset from=
    if [[ -v o_from ]]; then
        from=$o_from
    elif [[ -n ${MUSTER_SLUG:-} ]]; then
        from=$MUSTER_SLUG
    elif [[ $PWD == $HOME/pane/* ]]; then
        from=${PWD#$HOME/pane/}
        from=${from//\//-}
    fi
    [[ -z $from ]] || muster_address $from

    muster_timeout_command
    typeset timeout_command=$REPLY message
    message=$($timeout_command 60s cat)
    integer input_status=$?
    if (( input_status == 124 )); then
        abend "fatal: timed out waiting for a message on standard input; use: print -r -- 'message' | muster messages broadcast --from ${from:-sender}"
    elif (( input_status )); then
        abend 'fatal: unable to read message from standard input'
    fi

    typeset inventory recipients_json recipient payload response
    inventory=$("${zshctl[argzero]:A}" windows --json) \
        || abend 'fatal: unable to inventory Muster windows'
    recipients_json=$(jq -ce --arg from "$from" '
        [
            .[] |
            select(
                .harness == "codex" and
                .address == .window and
                .address != $from
            ) |
            .address
        ]
    ' <<< "$inventory") || abend 'fatal: unable to select broadcast recipients'

    typeset -a recipients=( ${(f)"$(jq -r '.[]' <<< "$recipients_json")"} )
    typeset -a delivered=() failed=()
    for recipient in $recipients; do
        if [[ ! -d $HOME/pane/$recipient ]]; then
            print -r -u2 -- "warning: no window exists for broadcast recipient: $recipient"
            failed+=( $recipient )
            continue
        fi

        payload=$(jq -cn \
            --arg slug "$recipient" \
            --arg from "$from" \
            --arg message "$message" \
            '{ slug: $slug, from: $from, message: $message }') \
            || abend 'fatal: unable to encode broadcast message'
        if response=$(muster_messages_remote send "$payload"); then
            delivered+=( $recipient )
        else
            print -r -u2 -- "warning: broadcast delivery failed: $recipient"
            failed+=( $recipient )
        fi
    done

    typeset delivered_json failed_json broadcast_status=ok
    delivered_json=$(printf '%s\n' $delivered | jq -Rsc 'split("\n") | map(select(length > 0))') \
        || abend 'fatal: unable to encode delivered recipients'
    failed_json=$(printf '%s\n' $failed | jq -Rsc 'split("\n") | map(select(length > 0))') \
        || abend 'fatal: unable to encode failed recipients'
    (( ${#failed} )) && broadcast_status=partial
    jq -cn \
        --arg status "$broadcast_status" \
        --argjson delivered "$delivered_json" \
        --argjson failed "$failed_json" \
        '{status: $status, delivered: $delivered, failed: $failed}'

    (( ! ${#failed} ))
}
