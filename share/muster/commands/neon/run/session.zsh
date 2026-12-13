# Run only inside the private tmux pane. Detaching the popup must not
# interrupt registration or start another writer for the conversation.
emulate -L zsh
typeset agy_bin=$1 state=$2 room=$2/neon/$MUSTER_WINDOW_SLUG
typeset agy_settings
agy_settings=$(jq -cn --arg state "$state" '{
    permissions: {
        allow: ["command(muster)", ("write_file(" + $state + ")")]
    }
}') || exit 1
typeset -a agy_args=(
    --model gemini-4-neon-xhigh
    --add-dir "$HOME/code"
    --add-dir "$state"
    --settings "$agy_settings"
)
typeset uuid='\A[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\z'
typeset sid

function fail {
    print -ru2 -- "fatal: $MUSTER_SLUG: $1"
    print -ru2 -- "Check Neon state at $room before retrying."
    [[ ! -t 0 ]] || read -r '?Press Return to close.'
    exit 1
}

[[ ! -e $state/rename.lock ]] || fail 'window rename in progress'
[[ . -ef $HOME/pane/$MUSTER_WINDOW_SLUG ]] || fail 'not in the window directory'
[[ ! -L $state/neon && ! -L $room ]] || fail 'unexpected symbolic link in Neon state'
if [[ -e $room ]]; then
    [[ -d $room && -f $room/sid && ! -L $room/sid ]] ||
        fail 'missing or unsafe sid; registration may have been interrupted'
    sid=$(jq -Rers --arg uuid "$uuid" 'rtrimstr("\n") | select(test($uuid))' $room/sid) ||
        fail 'invalid conversation UUID in sid'
else
    # Reserve before Ping. Even a crash after agy creates a conversation but
    # before we learn its ID must not silently create a second conversation.
    typeset mask=$(umask)
    umask 077
    mkdir -p $state/neon && mkdir $room || fail 'cannot reserve registration'
    print -r -- "Registering $MUSTER_SLUG with Antigravity (Ping.) ..."
    "$agy_bin" "${(@)agy_args}" --output-format json -p 'Ping.' \
        > $room/bootstrap.json 2> $room/bootstrap.stderr ||
        fail "agy exited $?; see bootstrap.json and bootstrap.stderr"
    sid=$(jq -ers --arg uuid "$uuid" '
        select(length == 1) | .[0] | select(.status == "SUCCESS") |
        .conversation_id | select(type == "string" and test($uuid))
    ' $room/bootstrap.json) || fail 'expected one SUCCESS and a full conversation UUID in bootstrap.json'

    typeset staged
    staged=$(mktemp $room/.sid.XXXXXX) || fail 'cannot stage sid; see bootstrap.json'
    [[ ! -e $room/sid && ! -L $room/sid ]] &&
        print -r -- "$sid" > $staged && ln $staged $room/sid ||
        fail 'cannot install sid; see bootstrap.json'
    rm -f $staged $room/bootstrap.json $room/bootstrap.stderr
    umask $mask
fi

exec "$agy_bin" "${(@)agy_args}" --conversation "$sid"
