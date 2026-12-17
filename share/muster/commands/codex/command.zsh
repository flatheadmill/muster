function :help:codex {
    help=$(<${functions_source[:help:codex]:A:h}/help.md)
}

function :args:codex {
    eval "$(args -CU -bx h,help -- "$@")"
}

function codex_main_config_file {
    typeset slug=$1
    muster_window_slug "$slug"
    muster_state_root
    typeset state_root=$REPLY ancestor parent directory
    while [[ $state_root != / && $state_root == */ ]]; do
        state_root=${state_root%/}
    done

    # Missing state is normal, but inaccessible state must not select defaults.
    ancestor=$state_root
    while [[ ! -e $ancestor && ! -L $ancestor ]]; do
        parent=${ancestor:h}
        [[ $parent != $ancestor ]] \
            || abend 'fatal: cannot resolve Muster state root: %s' "$state_root"
        ancestor=$parent
    done
    [[ -d $ancestor && -x $ancestor ]] \
        || abend 'fatal: Muster state root has an unsearchable ancestor: %s' "$ancestor"
    for directory in "$state_root" "$state_root/codex" "$state_root/codex/$slug"; do
        [[ -e $directory || -L $directory ]] || continue
        [[ -d $directory && -r $directory && -x $directory ]] \
            || abend 'fatal: Codex state must be a readable directory: %s' "$directory"
        [[ $directory == $state_root || ! -L $directory ]] \
            || abend 'fatal: Codex state must not be a symbolic link: %s' "$directory"
    done
    REPLY=$state_root/codex/$slug/config.json
}

function codex_main_config_validate {
    jq -ce --slurp '
        if length == 1 and
            (.[0] | type == "object" and
                keys == ["effort", "model"] and
                (.model | type == "string" and length > 0 and
                    (test("[\u0000-\u001f\u007f]") | not) and test("\\S")) and
                (.effort | . == "low" or . == "medium" or . == "high" or . == "xhigh"))
        then .[0]
        else error("expected model and effort (low, medium, high, or xhigh)")
        end
    '
}

function codex_main_settings {
    codex_main_config_file "$1"
    typeset config=$REPLY value
    codex_main_model=gpt-6.2-sol
    codex_main_effort=medium
    [[ -e $config || -L $config ]] || return 0
    [[ -f $config && ! -L $config && -r $config ]] \
        || abend 'fatal: main Codex configuration must be an ordinary readable file: %s' "$config"
    value=$(codex_main_config_validate < "$config" 2>/dev/null) \
        || abend 'fatal: invalid main Codex configuration in %s' "$config"
    codex_main_model=$(jq -r '.model' <<< "$value")
    codex_main_effort=$(jq -r '.effort' <<< "$value")
}

function codex_system_prompt {
    typeset slug=$1 directory=${2:-}
    if [[ -z $directory ]]; then
        muster_state_root
        directory=$REPLY/codex/$slug
    fi
    typeset prompt=$directory/system-prompt.md
    mkdir -p -- $directory || abend 'fatal: unable to create Codex state: %s' "$directory"
    typeset staged=$(mktemp $directory/.prompt.XXXXXX) \
        || abend 'fatal: unable to stage system prompt'
    muster_prompt > $staged || abend 'fatal: unable to read system prompt'
    mv $staged $prompt || abend 'fatal: unable to install system prompt'
    REPLY=$prompt
}

function codex_uses_muster_system_prompt {
    typeset slug=$1 address=$2
    [[ $address == $slug || $address == ${slug}-astra || $address == ${slug}-sol ]]
}

function codex_developer_instructions {
    typeset slug=$1 address=$2 participant=main
    if [[ $address != $slug ]]; then
        [[ $address == ${slug}-* ]] \
            || abend 'fatal: Codex participant address does not belong to %s: %s' \
                "$slug" "$address"
        participant=${address#${slug}-}
    fi
    typeset instructions=$HOME/code/athenaeum/projects/$slug/system-prompts/$participant.md
    [[ -e $instructions || -L $instructions ]] || return 1
    [[ -f $instructions && ! -L $instructions && -r $instructions ]] \
        || abend 'fatal: Codex developer instructions must be an ordinary readable file: %s' \
            "$instructions"
    REPLY=$instructions
}

function codex_daemon_settings {
    typeset slug=$1
    typeset address=${2:-$slug}
    typeset model=${3:-gpt-5.6-sol}
    typeset effort=${4:-}
    # Creation, attachment, and nudges all build their settings here. Named
    # seats retain the saved settings supplied by their existing reader.
    if [[ $address == $slug ]]; then
        codex_main_settings "$slug"
        model=$codex_main_model
        effort=$codex_main_effort
    fi
    typeset code_root=$HOME/code
    typeset pane_root=$HOME/pane
    typeset pinniped_root=$HOME/.config/pinniped
    typeset postcard_config_root=${XDG_CONFIG_HOME:-$HOME/.config}/postcard
    typeset postcard_state_root=${XDG_STATE_HOME:-$HOME/.local/state}/postcard
    typeset missive_config_root=${XDG_CONFIG_HOME:-$HOME/.config}/missive
    typeset missive_state_root=${XDG_STATE_HOME:-$HOME/.local/state}/missive
    typeset hobnob_state_root=${XDG_STATE_HOME:-$HOME/.local/state}/hobnob
    typeset hobnob_socket=$hobnob_state_root/participant.socket
    typeset ssh_socket=$HOME/.ssh/agent/local
    typeset dls_socket=${DLS_SOCKET:-${XDG_RUNTIME_DIR:-$HOME/.local/state/dls}/dls.socket}
    typeset mcp_url="http://localhost:6502/mcp/$slug"

    muster_state_root
    typeset muster_root=$REPLY
    typeset codex_state=$muster_root/codex
    codex_daemon_socket=$codex_state/app-server.sock
    codex_daemon_nudge_queue=$codex_state/nudges
    codex_daemon_model=$model
    codex_daemon_effort=$effort
    codex_daemon_address=$address
    codex_daemon_cwd=$pane_root/$slug
    # A shared app-server can resume a thread before its pane config is trusted.
    # Carry the window's MCP route on the thread as part of every resume.
    codex_daemon_resume_config=$(jq -cn \
        --arg model "$codex_daemon_model" \
        --arg effort "$codex_daemon_effort" \
        --arg cwd "$codex_daemon_cwd" \
        --arg code_root "$code_root" \
        --arg pane_root "$pane_root" \
        --arg pinniped_root "$pinniped_root" \
        --arg postcard_config_root "$postcard_config_root" \
        --arg postcard_state_root "$postcard_state_root" \
        --arg missive_config_root "$missive_config_root" \
        --arg missive_state_root "$missive_state_root" \
        --arg hobnob_state_root "$hobnob_state_root" \
        --arg hobnob_socket "$hobnob_socket" \
        --arg muster_root "$muster_root" \
        --arg ssh_socket "$ssh_socket" \
        --arg dls_socket "$dls_socket" \
        --arg window_slug "$slug" \
        --arg agent_slug "$codex_daemon_address" \
        --arg mcp_url "$mcp_url" '
        ({
            model: $model,
            cwd: $cwd,
            runtimeWorkspaceRoots: [$code_root, $pane_root, $muster_root, $pinniped_root, $postcard_config_root, $postcard_state_root, $missive_config_root, $missive_state_root, $hobnob_state_root],
            approvalPolicy: "on-request",
            approvalsReviewer: "auto_review",
            permissions: "muster",
            config: ({
                default_permissions: "muster",
                permissions: {
                    muster: {
                        extends: ":workspace",
                        workspace_roots: {
                            ($code_root): true,
                            ($pane_root): true,
                            ($muster_root): true,
                            ($pinniped_root): true,
                            ($postcard_config_root): true,
                            ($postcard_state_root): true,
                            ($missive_config_root): true,
                            ($missive_state_root): true,
                            ($hobnob_state_root): true
                        },
                        network: {
                            enabled: true,
                            unix_sockets: {
                                ($dls_socket): "allow",
                                ($postcard_state_root + "/follows/control.sock"): "allow",
                                ($ssh_socket): "allow",
                                ($hobnob_socket): "allow"
                            }
                        }
                    }
                },
                shell_environment_policy: {
                    set: {
                        MUSTER_WINDOW_SLUG: $window_slug,
                        MUSTER_SLUG: $agent_slug
                    }
                },
                agents: {enabled: false},
                features: {
                    apps: false,
                    multi_agent: false,
                    multi_agent_v2: false
                },
                mcp_servers: {
                    o: {
                        url: $mcp_url,
                        default_tools_approval_mode: "prompt",
                        tools: {
                            tools: {approval_mode: "approve"},
                            approve: {approval_mode: "approve"}
                        }
                    }
                }
            } + if $effort == "" then {} else {model_reasoning_effort: $effort} end)
        })
    ')
    if codex_developer_instructions "$slug" "$address"; then
        codex_daemon_resume_config=$(jq -c --rawfile instructions "$REPLY" \
            '. + {developerInstructions: $instructions}' \
            <<< "$codex_daemon_resume_config") \
            || abend 'fatal: unable to encode Codex developer instructions'
    fi
    codex_mcp_cli_args=(
        --disable apps
        --disable multi_agent
        --disable multi_agent_v2
        -c 'agents.enabled=false'
        -c "mcp_servers.o.url=\"$mcp_url\""
        -c 'mcp_servers.o.default_tools_approval_mode="prompt"'
        -c 'mcp_servers.o.tools.tools.approval_mode="approve"'
        -c 'mcp_servers.o.tools.approve.approval_mode="approve"'
    )
    # Remote resume restores permissions configured by the server-side probe.
    # Codex rejects permission overrides supplied by the attaching TUI.
    codex_daemon_cli_args=(
        --cd "$codex_daemon_cwd"
        --model "$codex_daemon_model"
        -c "shell_environment_policy.set.MUSTER_WINDOW_SLUG=\"$slug\""
        -c "shell_environment_policy.set.MUSTER_SLUG=\"$codex_daemon_address\""
        "${(@)codex_mcp_cli_args}"
    )
    [[ -z $codex_daemon_effort ]] || codex_daemon_cli_args+=(
        -c "model_reasoning_effort=\"$codex_daemon_effort\""
    )
}

function codex_pane_configure {
    typeset slug=$1
    typeset codex_dir=~/pane/$slug/.codex
    typeset config=$codex_dir/config.toml
    typeset mcp_url="http://localhost:6502/mcp/$slug"
    typeset code_root=$HOME/code
    typeset pane_root=$HOME/pane
    typeset pinniped_root=$HOME/.config/pinniped
    typeset postcard_config_root=${XDG_CONFIG_HOME:-$HOME/.config}/postcard
    typeset postcard_state_root=${XDG_STATE_HOME:-$HOME/.local/state}/postcard
    typeset missive_config_root=${XDG_CONFIG_HOME:-$HOME/.config}/missive
    typeset missive_state_root=${XDG_STATE_HOME:-$HOME/.local/state}/missive
    typeset hobnob_state_root=${XDG_STATE_HOME:-$HOME/.local/state}/hobnob
    typeset hobnob_socket=$hobnob_state_root/participant.socket
    typeset ssh_socket=$HOME/.ssh/agent/local
    typeset dls_socket=${DLS_SOCKET:-${XDG_RUNTIME_DIR:-$HOME/.local/state/dls}/dls.socket}
    muster_state_root
    typeset muster_root=$REPLY
    typeset stage config_tmp staged_tmp validation
    typeset code_root_toml pane_root_toml pinniped_root_toml postcard_config_root_toml postcard_state_root_toml missive_config_root_toml missive_state_root_toml hobnob_state_root_toml hobnob_socket_toml muster_root_toml ssh_socket_toml dls_socket_toml

    code_root_toml=$(jq -Rn --arg value "$code_root" '$value') || return
    pane_root_toml=$(jq -Rn --arg value "$pane_root" '$value') || return
    pinniped_root_toml=$(jq -Rn --arg value "$pinniped_root" '$value') || return
    postcard_config_root_toml=$(jq -Rn --arg value "$postcard_config_root" '$value') || return
    postcard_state_root_toml=$(jq -Rn --arg value "$postcard_state_root" '$value') || return
    missive_config_root_toml=$(jq -Rn --arg value "$missive_config_root" '$value') || return
    missive_state_root_toml=$(jq -Rn --arg value "$missive_state_root" '$value') || return
    hobnob_state_root_toml=$(jq -Rn --arg value "$hobnob_state_root" '$value') || return
    hobnob_socket_toml=$(jq -Rn --arg value "$hobnob_socket" '$value') || return
    muster_root_toml=$(jq -Rn --arg value "$muster_root" '$value') || return
    ssh_socket_toml=$(jq -Rn --arg value "$ssh_socket" '$value') || return
    typeset postcard_socket_toml=$(jq -Rn --arg value "$postcard_state_root/follows/control.sock" '$value') || return
    dls_socket_toml=$(jq -Rn --arg value "$dls_socket" '$value') || return

    mkdir -p $codex_dir
    stage=$(mktemp -d $codex_dir/.configure.XXXXXX)
    [[ ! -f $config ]] || cp $config $stage/config.toml

    {
        CODEX_HOME=$stage codex mcp add o --url "$mcp_url" >/dev/null \
            || abend 'fatal: unable to configure Easement MCP for %s' "$slug"

        staged_tmp=$(mktemp $stage/.config.toml.XXXXXX)
        awk '
            BEGIN { print "default_permissions = \"muster\""; print "" }
            !table && /^[[:space:]]*default_permissions[[:space:]]*=/ { next }
            /^[[:space:]]*\[/ { table = 1 }
            /^\[permissions\.muster([.][^]]+)?\]$/ { skip = 1; next }
            /^\[/ { skip = 0 }
            skip { next }
            { print }
            /^\[mcp_servers\.o\]$/ {
                print "default_tools_approval_mode = \"prompt\""
                print "tools.tools.approval_mode = \"approve\""
                print "tools.approve.approval_mode = \"approve\""
            }
        ' $stage/config.toml > $staged_tmp \
            || abend 'fatal: unable to prepare %s' "$config"
        mv $staged_tmp $stage/config.toml
        staged_tmp=

        heredoc -f \
            "$code_root_toml" \
            "$pane_root_toml" \
            "$muster_root_toml" \
            "$pinniped_root_toml" \
            "$postcard_config_root_toml" \
            "$postcard_state_root_toml" \
            "$missive_config_root_toml" \
            "$missive_state_root_toml" \
            "$hobnob_state_root_toml" \
            "$dls_socket_toml" \
            "$postcard_socket_toml" \
            "$ssh_socket_toml" \
            "$hobnob_socket_toml" \
            >> $stage/config.toml <<'        EOF'

            [permissions.muster]
            extends = ":workspace"

            [permissions.muster.workspace_roots]
            %s = true
            %s = true
            %s = true
            %s = true
            %s = true
            %s = true
            %s = true
            %s = true
            %s = true

            [permissions.muster.network]
            enabled = true

            [permissions.muster.network.unix_sockets]
            %s = "allow"
            %s = "allow"
            %s = "allow"
            %s = "allow"
        EOF

        validation=$(CODEX_HOME=$stage codex app-server --strict-config </dev/null 2>&1) \
            || abend "fatal: Codex rejected $config:\n$validation"

        config_tmp=$(mktemp $codex_dir/.config.toml.XXXXXX)
        cp $stage/config.toml $config_tmp
        mv $config_tmp $config
        config_tmp=
    } always {
        [[ -z $config_tmp ]] || rm -f $config_tmp
        [[ -z $staged_tmp ]] || rm -f $staged_tmp
        [[ -z $stage ]] || rm -rf $stage
    }
}

function codex_nudge_bin {
    print -r -- ${functions_source[codex_nudge_bin]:A:h:h:h:h:h}/bin/codex-nudge
}

function codex_nudge_relay_bin {
    print -r -- ${functions_source[codex_nudge_relay_bin]:A:h:h:h:h:h}/bin/codex-nudge-relay
}

function codex_session_file {
    typeset slug=$1
    typeset seat=${2:-}
    muster_state_root
    if [[ -n $seat ]]; then
        REPLY=$REPLY/codex/$slug/seats/$seat/sid.json
    else
        REPLY=$REPLY/codex/$slug/sid.json
    fi
}

function codex_seat_config_file {
    typeset slug=$1 seat=$2
    muster_state_root
    REPLY=$REPLY/codex/$slug/seats/$seat/config.json
}

function codex_seat_settings {
    typeset slug=$1 seat=$2
    muster_window_slug $slug
    muster_window_slug $seat

    codex_seat_config_file $slug $seat
    typeset config=$REPLY
    [[ -f $config ]] || abend 'fatal: unknown Codex seat: %s-%s' "$slug" "$seat"

    codex_seat_address=$(jq -er '.address | strings | select(length > 0)' $config 2>/dev/null) \
        || abend 'fatal: Codex seat has no address: %s-%s' "$slug" "$seat"
    codex_seat_model=$(jq -er '.model | strings | select(length > 0)' $config 2>/dev/null) \
        || abend 'fatal: Codex seat has no model: %s-%s' "$slug" "$seat"
    codex_seat_effort=$(jq -er '.effort | strings | select(length > 0)' $config 2>/dev/null) \
        || abend 'fatal: Codex seat has no effort: %s-%s' "$slug" "$seat"

    [[ $codex_seat_address == ${slug}-${seat} ]] \
        || abend 'fatal: Codex seat address does not match %s-%s' "$slug" "$seat"
    muster_address $codex_seat_address
    case $codex_seat_effort in
        (low|medium|high|xhigh) ;;
        (*) abend 'fatal: invalid Codex effort for %s: %s' "$codex_seat_address" "$codex_seat_effort" ;;
    esac
}

function codex_session_id_read {
    typeset sid_file=$1
    [[ -f $sid_file ]] || return 1

    REPLY=$(jq -er 'select(type == "string" and length > 0)' $sid_file 2>/dev/null) \
        || abend 'fatal: invalid codex session id in %s' "$sid_file"
    [[ -n $REPLY ]] \
        || abend 'fatal: invalid codex session id in %s' "$sid_file"
}

function codex_session_start {
    typeset slug=$1
    typeset sid_file=$2
    typeset address=${3:-$slug}
    typeset model=${4:-gpt-5.6-sol}
    typeset effort=${5:-}
    typeset sid_dir=${sid_file:h}
    typeset lock=$sid_dir/sid.lock
    typeset sid_tmp response session_id
    typeset lockfd

    mkdir -p $sid_dir
    touch $lock
    zmodload zsh/system
    zsystem flock -f lockfd $lock

    {
        if codex_session_id_read $sid_file; then
            return
        fi

        sid_tmp=$(mktemp $sid_dir/.sid.json.XXXXXX) \
            || abend 'fatal: unable to prepare codex session id for slug %s' "$slug"

        codex_daemon_settings $slug $address $model $effort
        if codex_uses_muster_system_prompt $slug $address; then
            codex_system_prompt $slug $sid_dir
            codex_daemon_resume_config=$(jq -c --rawfile prompt "$REPLY" \
                '. + {baseInstructions: $prompt}' <<< "$codex_daemon_resume_config") \
                || abend 'fatal: unable to encode system prompt'
        fi
        codex_app_server_ensure $codex_daemon_socket
        response=$(
            "$(codex_nudge_bin)" \
                --socket "$codex_daemon_socket" \
                --start-thread \
                --resume-config "$codex_daemon_resume_config"
        ) || abend 'fatal: unable to start codex session for slug %s' "$slug"

        session_id=$(print -r -- "$response" | jq -er \
            '.threadId | select(type == "string" and length > 0)' 2>/dev/null) \
            || abend 'fatal: Codex returned no session id for slug %s' "$slug"
        [[ -n $session_id ]] \
            || abend 'fatal: Codex returned no session id for slug %s' "$slug"

        jq -Rn --arg sid "$session_id" '$sid' > $sid_tmp \
            || abend 'fatal: unable to write codex session id for slug %s' "$slug"
        codex_session_id_read $sid_tmp
        mv $sid_tmp $sid_file \
            || abend 'fatal: unable to install codex session id for slug %s' "$slug"
        sid_tmp=
        REPLY=$session_id
    } always {
        [[ -z $sid_tmp ]] || rm -f $sid_tmp
        zsystem flock -u $lockfd
    }
}

function codex_app_server_running {
    typeset socket=$1
    [[ -S $socket ]] || return 1
    "$(codex_nudge_bin)" --socket "$socket" --initialize-only >/dev/null 2>&1
}

function codex_nudge_relay_ensure {
    typeset socket=$1
    typeset queue=$2
    typeset state_dir=${socket:h}
    typeset pid_file=$state_dir/nudge-relay.pid
    typeset control=$state_dir/nudge-relay.sock
    typeset lock=$state_dir/nudge-relay.lock
    typeset log=$state_dir/nudge-relay.log
    typeset relay_pid

    mkdir -p $state_dir $queue
    touch $lock
    zmodload zsh/system
    typeset lockfd
    zsystem flock -f lockfd $lock

    if "$(codex_nudge_relay_bin)" --control "$control" --probe; then
        zsystem flock -u $lockfd
        return
    fi

    rm -f $pid_file
    relay_pid=$("$(codex_nudge_relay_bin)" \
        --socket "$socket" \
        --queue "$queue" \
        --control "$control" \
        --start \
        --log "$log") \
        || abend 'fatal: unable to start Codex nudge relay; see %s' "$log"
    print -r -- $relay_pid > $pid_file

    integer attempt
    for attempt in {1..50}; do
        if "$(codex_nudge_relay_bin)" --control "$control" --probe; then
            zsystem flock -u $lockfd
            return
        fi
        sleep 0.02
    done
    abend 'fatal: Codex nudge relay did not become ready; see %s' "$log"
}

function codex_app_server_ensure {
    typeset socket=$1
    typeset state_dir=${socket:h}
    typeset pid_file=$state_dir/app-server.pid
    typeset lock=$state_dir/app-server.lock
    typeset log=$state_dir/app-server.log

    mkdir -p $state_dir ${log:h}
    touch $lock
    zmodload zsh/system
    typeset lockfd
    zsystem flock -f lockfd $lock

    if codex_app_server_running "$socket"; then
        codex_nudge_relay_ensure "$socket" "$codex_daemon_nudge_queue"
        zsystem flock -u $lockfd
        return
    fi

    typeset old_pid signal_error
    [[ -f $pid_file ]] && old_pid=$(<$pid_file)
    if [[ -n $old_pid ]]; then
        [[ $old_pid == <-> ]] \
            || abend 'fatal: invalid Codex app-server pid in %s' "$pid_file"
        if signal_error=$(kill -0 $old_pid 2>&1); then
            abend 'fatal: Codex app-server pid %s is running but %s is unavailable' "$old_pid" "$socket"
        fi
        [[ $signal_error == *'no such process'* ]] \
            || abend 'fatal: unable to establish whether Codex app-server pid %s is running' "$old_pid"
    fi

    # An existing endpoint may belong to a healthy daemon that this caller's
    # sandbox cannot reach. Remove it only when Muster's recorded process is
    # definitively gone; an absent PID or an ownership error proves nothing.
    if [[ -e $socket || -L $socket ]]; then
        [[ ! -L $socket && -n $old_pid ]] \
            || abend 'fatal: shared Codex app-server at %s is unavailable' "$socket"
        rm -f $socket
    fi
    rm -f $pid_file
    muster_ssh_socket
    typeset -a ssh_environment=()
    [[ -z $REPLY ]] || ssh_environment=( SSH_AUTH_SOCK=$REPLY )
    typeset server_pid=$(
        env "${ssh_environment[@]}" \
            "$(codex_nudge_bin)" \
                --socket "$socket" \
                --start-server \
                --log "$log" \
                --resume-config "$codex_daemon_resume_config"
    )
    print -r -- $server_pid > $pid_file

    integer attempt
    for attempt in {1..50}; do
        if codex_app_server_running "$socket"; then
            codex_nudge_relay_ensure "$socket" "$codex_daemon_nudge_queue"
            zsystem flock -u $lockfd
            return
        fi
        kill -0 $server_pid 2>/dev/null \
            || abend 'fatal: Codex app-server exited during startup; see %s' "$log"
        sleep 0.1
    done

    abend 'fatal: Codex app-server did not become ready at %s; see %s' "$socket" "$log"
}

function :execute:codex {
    delegate "$@"
}
