#!/usr/bin/env zsh

emulate -L zsh
typeset root=${ZSH_ARGZERO:A:h:h} zshctl=${ZSHCTL:-$(command -v zshctl)}
typeset work=$(mktemp -d ${TMPDIR:-/tmp}/muster-neon.XXXXXX) || exit 1
trap 'rm -rf -- "$work"' EXIT
typeset fixture_home="$work/home with spaces" state="$work/test state" fake_bin=$work/bin
typeset room=$state/neon/widget pane=$fixture_home/pane/widget
typeset sid=aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa
typeset success='{"status":"SUCCESS","conversation_id":"'$sid'"}'
typeset run_err run_out
integer failures=0 run_code=0
mkdir -p $fake_bin $pane $fixture_home/code
export MUSTER_TEST_WORK=$work

# Run the actual pane program synchronously. A live marker models an already
# running session; no Antigravity process or real tmux server is contacted.
cat > $fake_bin/tmux <<'EOF'
#!/usr/bin/env zsh
typeset work=$MUSTER_TEST_WORK server=default
print -r -- "$*" >> $work/tmux
if [[ $1 == -L ]]; then server=$2; shift 2; fi
case $1 in
    (has-session)
        if [[ $server == muster-neon ]]; then
            if [[ -e $work/broken ]]; then print -ru2 -- 'permission denied'; exit 1; fi
            [[ -d $MUSTER_STATE_HOME/rename.lock && $3 == "=$MUSTER_TEST_RACE" ]] && exit 0
            [[ $3 == "=$MUSTER_TEST_LIVE" ]] && exit 0
        fi
        print -ru2 -- "can't find session: $3"
        exit 1 ;;
    (display-message) print -r -- fixture-client ;;
    (show-environment)
        if [[ $3 == MUSTER_TERMINAL_FOREGROUND ]]; then print -r -- "$3=#ffffff"
        else print -r -- "$3=#282c34"; fi ;;
    (new-session)
        [[ $server == muster-neon && -z $TMUX && -z $CODEX_THREAD_ID && $COLORTERM == truecolor ]] || exit 97
        shift
        while (( $# )); do
            case $1 in
                (-d) shift ;;
                (-s) [[ $2 == widget-neon ]] || exit 96; shift 2 ;;
                (-c) cd -P -- "$2" || exit 95; shift 2 ;;
                (-e) export "$2"; shift 2 ;;
                (*) break ;;
            esac
        done
        exec "$@" </dev/null ;;
    (list-panes|list-windows|display-popup|set-option|unbind-key|bind-key) ;;
    (*) print -ru2 -- "unexpected tmux invocation: $*"; exit 98 ;;
esac
EOF
cat > $fake_bin/agy <<'EOF'
#!/usr/bin/env zsh
typeset work=$MUSTER_TEST_WORK room=$MUSTER_STATE_HOME/neon/widget
jq -cn --args '{cwd:env.PWD,slug:env.MUSTER_SLUG,window:env.MUSTER_WINDOW_SLUG,args:$ARGS.positional}' \
    -- "$@" >> $work/agy
if (( $argv[(I)--output-format] )); then
    [[ -d $room && ! -e $room/sid ]] || exit 94
    [[ ! -e $work/conflict ]] || print -r -- conflict > $room/sid
    print -ru2 -- 'fixture diagnostic'
    cat $work/reply
    exit ${MUSTER_TEST_EXIT:-0}
fi
integer conversation=$argv[(I)--conversation]
typeset expected=${argv[conversation + 1]:-}
(( conversation )) && [[ -f $room/sid && "$(<$room/sid)" == "$expected" ]] || exit 93
EOF
print -rl -- '#!/bin/sh' 'exit 98' > $fake_bin/codex
chmod +x $fake_bin/*

function cli {
    env -u CODEX_HOME -u CLAUDE_CONFIG_DIR -u GROK_HOME -u MUSTER_MESSAGES_SSH \
        HOME=$fixture_home XDG_CONFIG_HOME=$fixture_home/.config MUSTER_STATE_HOME=$state \
        TMUX=fixture CODEX_THREAD_ID=outer PATH=$fake_bin:$PATH ZSHCTL_HELP_TEXT=1 \
        "$zshctl" "$root/bin/muster" "$@" > $work/out 2> $work/err
    run_code=$?
    run_out=$(<$work/out)
    run_err=$(<$work/err)
}
function launch { cli neon run --slug widget; }
function check {
    typeset description=$1
    shift
    if "$@" >/dev/null; then print -r -- "ok: $description"
    else print -ru2 -- "FAIL: $description (exit=$run_code; out=$run_out; err=$run_err)"; (( failures++ )); fi
}
function refused { (( run_code != 0 )) && [[ $run_err == *$1* ]]; }
function calls { jq -es --argjson n $1 'length == $n' $work/agy; }
function reset_room {
    rm -rf -- $room
    : > $work/agy
    print -r -- "$success" > $work/reply
}

reset_room
mkdir -p $state/rename.lock
launch
check 'a concurrent rename blocks registration' refused 'window rename in progress'
check 'no Ping during rename' calls 0
rmdir $state/rename.lock
cli codex create --slug widget --seat neon --effort high
check 'Codex reserves neon' refused 'reserved participant seat: neon'
launch
check 'first launch succeeds' test $run_code -eq 0
typeset -a files=( $room/*(DN:t) )
check 'only the SID remains after registration' test "${(j: :)files}" = sid
check 'both invocations use the pane, identity, model, code and writable Muster state' jq -es \
    --arg cwd "${pane:A}" --arg code "$fixture_home/code" --arg state "${state:a}" --arg id "$sid" '
    ({permissions:{allow:["command(muster)", ("write_file(" + $state + ")")]}} | tojson) as $settings |
    ["--model","gemini-4-neon-xhigh","--add-dir",$code,"--add-dir",$state,"--settings",$settings] as $base |
    length == 2 and all(.[]; .cwd == $cwd and .slug == "widget-neon" and .window == "widget") and
    .[0].args == $base + ["--output-format","json","-p","Ping."] and
    .[1].args == $base + ["--conversation",$id]' $work/agy
check 'full-screen popup attaches to the private session' grep -F \
    "display-popup -c fixture-client -B -E -w 100% -h 100% env -u TMUX tmux -L muster-neon attach-session -d -t '=widget-neon'" $work/tmux
check 'terminal colors propagate' grep -F 'window-style fg=#ffffff,bg=#282c34' $work/tmux
MUSTER_TEST_LIVE=widget-neon launch
check 'a live seat reattaches' test $run_code -eq 0
check 'reattach never invokes agy' calls 2
launch
check 'a cold reopen resumes once without another Ping' jq -es 'length == 3 and .[2] == .[1]' $work/agy
cli windows --json
check 'inventory reports Antigravity at the Neon address' jq -e \
    '. == [{window:"widget",address:"widget-neon",harness:"antigravity"}]' $work/out

for address in widget-neon sprocket-neon; do
    MUSTER_TEST_LIVE=$address cli rename --slug widget --to sprocket
    check "rename refuses live $address" refused "participant session exists: $address"
done
MUSTER_TEST_RACE=widget-neon cli rename --slug widget --to sprocket
check 'rename rechecks liveness under the lock' refused 'participant session exists: widget-neon'
check 'failed revalidation releases the lock' test ! -e $state/rename.lock
touch $work/broken
cli rename --slug widget --to sprocket
check 'a tmux error is not evidence of a cold seat' refused 'cannot inspect Neon private sessions'
rm $work/broken
mkdir -p $state/messages/widget-neon
print -r -- cursor > $state/messages/widget-neon/.read
cli rename --slug widget --to sprocket
check 'cold rename succeeds' test $run_code -eq 0
check 'cold rename preserves the conversation' grep -Fx $sid $state/neon/sprocket/sid
check 'cold rename preserves the mailbox cursor' grep -Fx cursor $state/messages/sprocket-neon/.read
mkdir -p $pane

for kind in exit status uuid newline multiple malformed; do
    reset_room
    case $kind in
        (exit) export MUSTER_TEST_EXIT=7 ;;
        (status) print -r -- "${success/SUCCESS/ERROR}" > $work/reply ;;
        (uuid) print -r -- "${success/$sid/aaaaaaaa}" > $work/reply ;;
        (newline) jq '.conversation_id += "\n"' <<< $success > $work/reply ;;
        (multiple) print -rl -- "$success" "$success" > $work/reply ;;
        (malformed) print -r -- '{' > $work/reply ;;
    esac
    launch
    unset MUSTER_TEST_EXIT
    check "$kind: failed bootstrap is reported" refused 'bootstrap.json'
    check "$kind: no SID is installed" test ! -e $room/sid
    check "$kind: retains stdout" cmp $room/bootstrap.json $work/reply
    check "$kind: retains stderr" grep -Fx 'fixture diagnostic' $room/bootstrap.stderr
    launch
    check "$kind: no TUI or automatic retry" calls 1
done
reset_room
touch $work/conflict
launch
check 'a competing registration is not overwritten' grep -Fx conflict $room/sid
check 'failed publication never launches the TUI' calls 1
launch
check 'invalid registered state is rejected' refused 'invalid conversation UUID'
cli windows --json
check 'inventory rejects a malformed SID' refused 'invalid Antigravity session ID'
printf '%s\n\n' "$sid" > $room/sid
launch
check 'extra lines in sid are not trimmed away' refused 'invalid conversation UUID'
cli windows --json
check 'inventory rejects extra lines too' refused 'invalid Antigravity session ID'
rm $room/sid
ln -s $work/absent $room/sid
launch
check 'dangling SID is not replaced' refused 'unsafe sid'
check 'invalid state never starts agy' calls 1
reset_room
mkdir -p $state/codex/widget/seats/neon
launch
check 'legacy Codex ownership blocks Neon' refused 'owned by a Codex seat'
check 'collision is checked before Ping' calls 0

(( failures == 0 )) || exit 1
print -r -- 'neon: passed'
