#!/bin/zsh -f
setopt pipefail
typeset root=${ZSH_ARGZERO:A:h:h} fixture=$(mktemp -d /tmp/muster-return.XXXXXX)
typeset harness=$root/test/fixtures/mailbox-return/driver.zsh address=review
typeset state=$fixture/state fixture_home=$fixture/home
typeset -a isolated=( env HOME=$fixture_home XDG_CONFIG_HOME=$fixture/config XDG_STATE_HOME=$fixture/xdg
    MUSTER_TEST_NODE=$(node -p process.execPath) MUSTER_MESSAGES_SSH= MUSTER_STATE_HOME=$state )
function drive { "$isolated[@]" "$harness" "$1" "$address"; }
function ms { "$isolated[@]" "$state/fixture-cli/bin/muster" "$@"; }
mkdir -p "$fixture_home/pane/$address"
function cleanup { drive cleanup; rm -rf -- "$fixture"; }
trap 'cleanup; exit 1' INT TERM HUP
function check_unavailable_mailbox {
    setopt localoptions err_return
    typeset host=$1 warning=$2
    integer started=$SECONDS
    : > "$state/attachments"
    "$isolated[@]" MUSTER_MESSAGES_SSH="$host" "$harness" attach "$address" 2> "$fixture/attach-err"
    [[ $(<"$state/attachments") == 'no mailbox prompt' ]]
    rg -Fq -- "$warning" "$fixture/attach-err"
    (( SECONDS - started < 12 ))
    ms messages peek --slug "$address"
}
function exercise {
    setopt localoptions err_return
    drive setup
    # Rejected before the app-server starts. A live relay consumes that request.
    print -r -- 'first read instruction' | ms messages send --slug "$address" > "$fixture/send" 2> "$fixture/err"
    rg -q 'could not be nudged' "$fixture/err"
    rg -qx 'rejected' "$state/turns"
    [[ ! -f $state/codex/app-server.pid ]]
    ms messages peek --slug "$address"
    drive attach | rg -q 'first read instruction'
    if ms messages peek --slug "$address"; then return 1; fi
    # This time the relay accepted a turn. Stop before the scripted recipient reads.
    print -r -- 'second read instruction' | ms messages send --slug "$address" > "$fixture/send" 2> "$fixture/err"
    rg -q '^accepted fixture-thread You have messages:' "$state/turns"
    [[ ! -s $fixture/err ]]
    ms messages peek --slug "$address"
    drive down
    drive attach | rg -q 'second read instruction'
    if ms messages peek --slug "$address"; then return 1; fi
    drive attach
    [[ $(tail -1 "$state/attachments") == 'no mailbox prompt' ]]
    # If the relay itself was down, its queue also replays on attach. A fresh
    # attach can therefore have a redundant wake; it still drains one inbox file.
    drive down
    kill -TERM "$(<"$state/codex/nudge-relay.pid")"
    print -r -- 'queued read instruction' | ms messages send --slug "$address" > "$fixture/send" 2> "$fixture/err"
    rg -q 'remains queued' "$fixture/err"
    typeset -a queued=( "$state"/codex/nudges/requests/*.json(N.) )
    (( $#queued == 1 ))
    drive attach | rg -q 'queued read instruction'
    if ms messages peek --slug "$address"; then return 1; fi
    print -r -- 'mail during host outage' | ms messages send --slug "$address" > "$fixture/send"
    cat > "$state/fixture-cli/bin/ssh" <<'SSH'
#!/bin/zsh -f
[[ $2 == 'muster messages peek remote' ]] || exit 98
case $1 in
    (slow) exec sleep 20 ;;
    (failed) exit 1 ;;
    (*) exit 98 ;;
esac
SSH
    chmod +x "$state/fixture-cli/bin/ssh"
    check_unavailable_mailbox slow "mailbox check for $address timed out"
    check_unavailable_mailbox failed "could not check mailbox for $address"
    drive attach | rg -q 'mail during host outage'
    if ms messages peek --slug "$address"; then return 1; fi
    print -r -- 'mailbox-return: unread mail recovered; slow and failed mailbox checks permit ordinary resume'
}
exercise
integer result=$?
cleanup
exit $result
