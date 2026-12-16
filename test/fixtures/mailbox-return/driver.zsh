#!/bin/zsh -f
# setup/attach/cleanup run only with explicit disposable roots. Both the
# standalone Muster case and the optional Postcard crossing use this fixture.
setopt err_exit no_bgnice
typeset source_root=${ZSH_ARGZERO:A:h:h:h:h} fixture_bin=${ZSH_ARGZERO:A:h}
typeset action=$1 address=$2 state=$MUSTER_STATE_HOME/codex tree=$MUSTER_STATE_HOME/fixture-cli
[[ -n $MUSTER_STATE_HOME && -n $address && -d $HOME/pane/$address ]] || exit 98
case $action in
    (setup)
        mkdir -p "$tree/bin" "$state/$address" "$HOME/.ssh/agent"
        # The relay finds codex-nudge relative to its own executable. Use its
        # actual code and replace only the transport and terminal executable.
        cp -R "$source_root/share" "$tree/"
        cp "$source_root/bin/"{muster,codex-nudge-relay} "$tree/bin/"
        cp "$fixture_bin/"{codex,codex-nudge} "$tree/bin/"
        ln -s "$MUSTER_TEST_NODE" "$tree/bin/node"
        export PATH=$tree/bin:$PATH
        print -r -- '"fixture-thread"' > "$state/$address/sid.json"
        "$tree/bin/codex-nudge-relay" --control "$state/nudge-relay.sock" --socket "$state/app-server.sock" \
            --queue "$state/nudges" --start --log "$state/relay.log" > "$state/nudge-relay.pid"
        integer attempt
        for attempt in {1..60}; do
            [[ -S $state/nudge-relay.sock ]] && break
            sleep 0.05
        done
        [[ -S $state/nudge-relay.sock ]]
        ln -s "$state/nudge-relay.sock" "$HOME/.ssh/agent/local" ;;
    (attach)
        PATH="$tree/bin:$PATH" "$tree/bin/muster" codex tui --slug "$address" ;;
    (down)
        kill -TERM "$(<"$state/app-server.pid")"
        for attempt in {1..100}; do [[ ! -S $state/app-server.sock ]] && break; sleep 0.05; done
        [[ ! -S $state/app-server.sock ]] ;;
    (cleanup)
        for file in "$state/"{app-server,nudge-relay}.pid; do
            [[ ! -f $file ]] || kill -TERM "$(<"$file")" 2>/dev/null || :
        done ;;
    (*) exit 98 ;;
esac
