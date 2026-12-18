function :help:nudge:create {
    help=$(<${functions_source[:help:nudge:create]:A:h}/help.md)
}

function :args:nudge:create {
    typeset parsed
    parsed=$(args -bx h,help -s ,name s,slug n,seat ,cron -- "$@") || return
    eval "$parsed"
}

function :execute:nudge:create {
    (( ! $# )) || abend 'fatal: unexpected positional arguments'
    [[ -v o_slug && -v o_cron ]] || abend 'fatal: --slug and --cron are required'
    typeset nudge_home nudge_file nudge_fd REPLY
    muster_nudge_home
    muster_nudge_file "${o_name:-}"
    typeset -a cron_minute cron_hour cron_day_of_month cron_month cron_weekday
    typeset cron_day_match
    muster_nudge_cron_parse "$o_cron"

    typeset -a target=( --slug "$o_slug" )
    if [[ -v o_seat ]]; then
        muster_window_slug "$o_seat"
        target+=( --seat "$o_seat" )
    fi
    typeset thread input
    thread=$("${zshctl[argzero]:A}" codex nudge "${(@)target}" --identify) || return
    [[ -n $thread && $thread != *[[:cntrl:]]* ]] || abend 'fatal: invalid Codex thread id'

    # Finish reading stdin before taking the scheduler lock. Command
    # substitution would consume trailing newlines from the authorization.
    input=$(mktemp "$nudge_home/.prompt.XXXXXX") || return
    {
        cat > "$input" || abend 'fatal: could not read prompt'
        iconv -f UTF-8 -t UTF-8 "$input" >/dev/null || abend 'fatal: expected a UTF-8 prompt'
        muster_nudge_lock || return
        ! muster_omp_exists "$nudge_file" || abend 'fatal: nudge already exists: %s' "$o_name"
        muster_nudge_now || return
        muster_nudge_write -n --rawfile prompt "$input" \
            --arg name "$o_name" --arg slug "$o_slug" --arg seat "${o_seat:-}" \
            --arg thread "$thread" --arg cron "$o_cron" --argjson cursor "$REPLY" '
            if $prompt | test("\\S") then
                {version:1, $name, $slug, seat:($seat | if . == "" then null else . end),
                 $thread, $cron, $prompt, $cursor, pending:null, last:null, coalesced:0}
            else error("prompt is empty") end'
    } always {
        rm -f -- "$input"
    }
    print -r -- "$o_name"
}
