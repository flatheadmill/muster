function :help:codex:configure {
    help=$(<${functions_source[:help:codex:configure]:A:h}/help.md)
}

function :args:codex:configure {
    typeset parsed
    parsed=$(args -bx h,help ,clear -s s,slug n,seat m,model e,effort -- "$@") || exit $?
    eval "$parsed"
}

function :execute:codex:configure {
    [[ -v o_slug ]] || abend 'fatal: --slug is required'
    [[ $# -eq 0 ]] || abend 'fatal: unexpected positional arguments'
    muster_window_slug "$o_slug"
    if [[ -v o_seat ]]; then
        muster_window_slug "$o_seat"
        (( ! o_clear )) || abend 'fatal: --clear cannot be used with --seat'
    fi
    if (( o_clear )); then
        [[ ! -v o_model && ! -v o_effort ]] \
            || abend 'fatal: --clear cannot be combined with --model or --effort'
    else
        [[ -v o_model && -v o_effort ]] \
            || abend 'fatal: --model and --effort are required together (or use --clear)'
    fi

    typeset preference value config address= staged=
    if (( ! o_clear )); then
        preference=$(jq -cn --arg model "$o_model" --arg effort "$o_effort" \
            '{model: $model, effort: $effort}' | codex_main_config_validate 2>/dev/null) \
            || abend 'fatal: specify a nonempty model and effort low, medium, high, or xhigh'
    fi
    if [[ -v o_seat ]]; then
        codex_seat_config_file "$o_slug" "$o_seat"
        config=$REPLY
        [[ -e $config || -L $config ]] \
            || abend 'fatal: unknown Codex seat: %s-%s' "$o_slug" "$o_seat"
        [[ -f $config && ! -L $config ]] \
            || abend 'fatal: named Codex configuration must be an ordinary file: %s' "$config"
        codex_seat_settings "$o_slug" "$o_seat"
        address=$codex_seat_address
        value=$(jq -cn --arg address "$address" --argjson preference "$preference" \
            '$preference + {address: $address}') \
            || abend 'fatal: cannot encode named Codex configuration: %s' "$address"
    else
        codex_main_config_file "$o_slug"
        config=$REPLY
        value=$preference
    fi
    if [[ -e $config || -L $config ]]; then
        [[ -f $config && ! -L $config ]] \
            || abend 'fatal: Codex configuration must be an ordinary file: %s' "$config"
    fi

    if (( o_clear )); then
        if [[ -e $config ]]; then
            rm -- "$config" || abend 'fatal: cannot clear main Codex configuration: %s' "$config"
        fi
        print -r -- "Cleared main Codex preference for $o_slug; defaults apply on the next Muster resume or nudge."
    else
        mkdir -p -- "${config:h}" \
            || abend 'fatal: cannot create Codex state directory: %s' "${config:h}"
        {
            staged=$(mktemp "${config:h}/.config.XXXXXX") \
                || abend 'fatal: cannot stage Codex configuration: %s' "$config"
            print -r -- "$value" > "$staged" \
                || abend 'fatal: cannot write Codex configuration: %s' "$config"
            chmod 600 "$staged" \
                || abend 'fatal: cannot protect Codex configuration: %s' "$config"
            mv -- "$staged" "$config" \
                || abend 'fatal: cannot install Codex configuration: %s' "$config"
            staged=
        } always {
            [[ -z $staged ]] || rm -f -- "$staged"
        }
        if [[ -v o_seat ]]; then
            print -r -- "Saved Codex preference for $address; it applies on the next Muster resume or nudge."
        else
            print -r -- "Saved main Codex preference for $o_slug; it applies on the next Muster resume or nudge."
        fi
    fi
}
