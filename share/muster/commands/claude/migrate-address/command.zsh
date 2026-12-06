function :help:claude:migrate-address {
    help=$(<${functions_source[:help:claude:migrate-address]:A:h}/help.md)
}

function :args:claude:migrate-address {
    eval "$(args -bx h,help n,dry-run -- "$@")"
}

function muster_claude_migration_mailbox {
    typeset directory=$1 cursor
    muster_omp_directory $directory
    muster_omp_directory $directory/.inbox
    muster_omp_directory $directory/.outbox
    for cursor in .read .waited; do
        ! muster_omp_exists $directory/$cursor || muster_omp_file $directory/$cursor
    done
}

function muster_claude_migration_same_device {
    typeset source=$1 parent=$2 source_device parent_device
    if [[ $OSTYPE == darwin* ]]; then
        source_device=$(stat -f %d $source) && parent_device=$(stat -f %d $parent) ||
            abend 'fatal: cannot inspect filesystem for %s' "$source"
    else
        source_device=$(stat -c %d $source) && parent_device=$(stat -c %d $parent) ||
            abend 'fatal: cannot inspect filesystem for %s' "$source"
    fi
    [[ $source_device == $parent_device ]] ||
        abend 'fatal: migration requires a same-filesystem rename: %s' "$source"
}

function :execute:claude:migrate-address {
    emulate -L zsh
    [[ $# -eq 0 ]] || abend 'fatal: usage: muster claude migrate-address [--dry-run]'
    muster_messages_configure
    [[ -z ${MUSTER_MESSAGES_SSH:-} ]] ||
        abend 'fatal: Claude address migration requires local message storage'
    muster_state_root
    typeset state=${REPLY:A}
    typeset namespace=$state/claude messages=$state/messages
    muster_omp_directory $namespace
    muster_omp_directory $messages

    # This is an operator-run cold conversion, not a lock on live writers.
    # Read registrations directly: the launch helper would create missing IDs.
    typeset -A windows=()
    typeset entry slug sid_file sid transcript pane_dir old_mail new_mail action
    for entry in $namespace/*(N); do
        [[ -d $entry || -L $entry ]] || continue
        muster_omp_directory $entry
        sid_file=$entry/sid
        muster_omp_exists $sid_file || continue
        slug=${entry:t}
        muster_window_slug $slug
        windows[$slug]=1
    done
    for entry in $messages/*-claude(N) $messages/*-opus(N); do
        slug=${${entry:t}%-*}
        muster_window_slug $slug
        windows[$slug]=1
    done

    typeset sessions diagnostic session
    sessions=$(env -u TMUX LC_ALL=C tmux -L muster-claude list-sessions -F '#{session_name}' 2>&1)
    if (( $? )); then
        diagnostic=$sessions
        case $diagnostic in
            ("no server running on "*|"error connecting to "*" (No such file or directory)") sessions= ;;
            (*) abend 'fatal: cannot inspect Claude private sessions: %s' "$diagnostic" ;;
        esac
    fi
    typeset -a active=() rows=() sources=() destinations=() ids=() id_files=()
    for session in ${(f)sessions}; do
        [[ $session == *-claude || $session == *-opus ]] || continue
        slug=${session%-*}
        muster_window_slug $slug
        windows[$slug]=1
        active+=( $session )
    done

    for slug in ${(ok)windows}; do
        for session in ${slug}-claude ${slug}-opus; do
            if muster_codex_address_resolve $session; then
                abend 'fatal: Claude participant address is owned by a Codex seat: %s' "$session"
            fi
        done
        sid_file=$namespace/$slug/sid
        muster_omp_directory $namespace/$slug
        sid= transcript=
        if muster_omp_exists $sid_file; then
            muster_omp_file $sid_file
            sid=$(<$sid_file)
            jq -en --arg id "$sid" '
                $id | test("^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$")
            ' >/dev/null || abend 'fatal: invalid Claude session ID in %s' "$sid_file"
            id_files+=( $sid_file )
            ids+=( $sid )
            pane_dir=${HOME}/pane/$slug
            pane_dir=${pane_dir:A}
            transcript=${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects/${pane_dir//\//-}/$sid.jsonl
        fi
        old_mail=$messages/${slug}-claude
        new_mail=$messages/${slug}-opus
        muster_claude_migration_mailbox $old_mail
        muster_claude_migration_mailbox $new_mail
        action=absent
        if muster_omp_exists $old_mail; then
            ! muster_omp_exists $new_mail ||
                abend 'fatal: destination mailbox already exists: %s' "$new_mail"
            muster_claude_migration_same_device $old_mail $messages
            action=move
            sources+=( $old_mail )
            destinations+=( $new_mail )
        elif muster_omp_exists $new_mail; then
            action=present
        fi
        rows+=( "$(jq -cn --arg window "$slug" --arg sid "$sid" \
            --arg sid_file "$sid_file" --arg transcript "$transcript" \
            --argjson transcript_exists "$([[ -n $transcript && -f $transcript ]] && print true || print false)" \
            --arg source "$old_mail" --arg destination "$new_mail" --arg action "$action" '
                {window:$window, address:($window + "-opus"),
                 session_id:(if $sid == "" then null else $sid end), sid_file:$sid_file,
                 transcript:(if $transcript == "" then null else $transcript end),
                 transcript_exists:$transcript_exists,
                 mailbox:{source:$source, destination:$destination, action:$action}}
            ')" )
    done

    typeset manifest
    manifest=$(printf '%s\n' "${(@)rows}" | jq -s --arg root "$state" \
        --argjson active "$(jq -cn --args '$ARGS.positional' -- "${(@)active}")" '
            {state_root:$root, active_sessions:$active, cold:($active|length == 0), participants:.}
        ') || abend 'fatal: cannot encode Claude address preflight'
    if (( o_dry_run )); then
        print -r -- "$manifest"
        return
    fi
    (( ! ${#active} )) ||
        abend 'fatal: stop Claude/Opus sessions and their listeners before migration: %s' "${(j:, :)active}"

    # Publish the complete preflight before the first mutation. Save stdout if
    # an audit copy is wanted; recovery reads paths, not a saved phase counter.
    print -r -- "$manifest"
    integer index moved=0
    if (( ${#sources} )); then
        for index in {1..${#sources}}; do
            old_mail=$sources[$index]
            new_mail=$destinations[$index]
            muster_claude_migration_mailbox $old_mail
            [[ -d $old_mail ]] || abend 'fatal: source mailbox disappeared: %s' "$old_mail"
            ! muster_omp_exists $new_mail ||
                abend 'fatal: destination mailbox appeared after preflight: %s' "$new_mail"
            mv -- $old_mail $new_mail ||
                abend 'fatal: mailbox move failed; keep participants cold and rerun migrate-address: %s' "$old_mail"
            [[ ! -e $old_mail && ! -L $old_mail && -d $new_mail && ! -L $new_mail ]] ||
                abend 'fatal: unexpected mailbox state after move: %s' "$new_mail"
            (( moved++ ))
        done
    fi
    if (( ${#id_files} )); then
        for index in {1..${#id_files}}; do
            muster_omp_file $id_files[$index]
            [[ $(<$id_files[$index]) == $ids[$index] ]] ||
                abend 'fatal: session ID changed during cold migration: %s' "$id_files[$index]"
        done
    fi
    typeset -a remaining=( $messages/*-claude(N) )
    (( ! ${#remaining} )) || abend 'fatal: legacy mailboxes remain; keep participants cold and rerun migrate-address'
    print -ru2 -- "Claude address migration complete: $moved mailbox(es) moved; session IDs unchanged."
}
