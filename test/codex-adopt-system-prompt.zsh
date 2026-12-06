#!/usr/bin/env zsh

emulate -L zsh

typeset root=${ZSH_ARGZERO:A:h:h}
typeset work=$(mktemp -d ${TMPDIR:-/tmp}/muster-adopt-prompt.XXXXXX) || exit 1
trap 'rm -rf -- "$work"' EXIT
typeset fixture_home=$work/home state=$work/state fake_bin=$work/bin
typeset room=$state/codex/widget seat=$state/codex/widget/seats/astra
mkdir -p $fixture_home/code/athenaeum/docs \
    $fixture_home/code/athenaeum/projects/widget/system-prompts \
    $fixture_home/pane/widget $room $seat $fake_bin $work/log
print -r -- 'Generic system prompt.' > $fixture_home/code/athenaeum/docs/system-prompt.md
print -r -- 'Widget developer instructions.' \
    > $fixture_home/code/athenaeum/projects/widget/system-prompts/main.md
print -r -- 'Astra developer instructions.' \
    > $fixture_home/code/athenaeum/projects/widget/system-prompts/astra.md
print -r -- '{"model":"test-model","effort":"high"}' > $room/config.json
print -r -- \
    '{"address":"widget-astra","model":"astra-model","effort":"xhigh"}' \
    > $seat/config.json

cat > $work/runner.zsh <<'EOF'
emulate -L zsh
typeset -A zshctl
source "$MUSTER_TEST_ROOT/bin/muster"
source "$MUSTER_TEST_ROOT/share/muster/commands/codex/command.zsh"
source "$MUSTER_TEST_ROOT/share/muster/commands/codex/adopt-system-prompt/command.zsh"
function abend { printf "$1\n" "${@:2}" >&2; exit 1; }
function codex_app_server_ensure { :; }
function codex_nudge_bin { print -r -- "$MUSTER_TEST_WORK/bin/rpc"; }
typeset o_slug=$1
shift
if [[ ${1:-} == astra ]]; then
    typeset o_seat=$1
    shift
fi
:execute:codex:adopt-system-prompt "$@"
EOF

cat > $fake_bin/tmux <<'EOF'
#!/usr/bin/env zsh
if [[ $1 == list-panes ]]; then
    if [[ ${FAKE_TUI_ACTIVE:-0} == 1 ]]; then
        print -r -- 'main|widget|codex|widget'
    else
        print -r -- 'main|widget|zsh|widget'
    fi
    exit 0
fi
if [[ $1 == -L && $2 == muster-collaboration && $3 == has-session ]]; then
    if [[ ${FAKE_COLLABORATION_ACTIVE:-0} == 1 ]]; then
        exit 0
    fi
    print -u2 -- 'can'\''t find session: widget'
    exit 1
fi
if [[ $1 == -L && $2 == muster-codex && $3 == has-session ]]; then
    if [[ ${FAKE_SEAT_ACTIVE:-0} == 1 ]]; then
        exit 0
    fi
    print -u2 -- 'can'\''t find session: widget-astra'
    exit 1
fi
print -u2 -- "unexpected tmux invocation: $*"
exit 98
EOF

cat > $fake_bin/rpc <<'EOF'
#!/usr/bin/env zsh
typeset thread= config= operation=
while (( $# )); do
    case $1 in
        (--thread) thread=$2; shift 2 ;;
        (--resume-config) config=$2; shift 2 ;;
        (--read-thread) operation=read; shift ;;
        (--fork-thread) operation=fork; shift ;;
        (--socket) shift 2 ;;
        (*) print -u2 -- "unexpected rpc argument: $1"; exit 98 ;;
    esac
done
case $operation in
    (read)
        if [[ $thread == child-thread ]]; then
            print -r -- "{\"threadId\":\"$thread\",\"status\":{\"type\":\"${FAKE_CHILD_STATUS:-idle}\"}}"
        else
            print -r -- "{\"threadId\":\"$thread\",\"status\":{\"type\":\"${FAKE_PARENT_STATUS:-idle}\"}}"
        fi
        ;;
    (fork)
        [[ ${FAKE_FORK_FAILURE:-0} != 1 ]] || exit 97
        print -r -- "$thread" > "$MUSTER_TEST_WORK/log/fork-parent"
        print -r -- "$config" > "$MUSTER_TEST_WORK/log/fork-config.json"
        print -r -- '{"threadId":"child-thread"}'
        ;;
    (*) exit 98 ;;
esac
EOF
chmod +x $fake_bin/{tmux,rpc}

export MUSTER_TEST_ROOT=$root MUSTER_TEST_WORK=$work
integer failures=0 run_code=0
typeset run_out= run_err=
function reset_state {
    print -r -- '"parent-thread"' > $room/sid.json
    rm -f $room/sid.previous.json $work/log/*(N)
    rm -rf $state/codex/nudges
}
function reset_seat_state {
    print -r -- '"astra-parent"' > $seat/sid.json
    rm -f $seat/sid.previous.json $seat/system-prompt.md $work/log/*(N)
    rm -rf $state/codex/nudges
}
function run {
    HOME=$fixture_home MUSTER_STATE_HOME=$state PATH=$fake_bin:$PATH \
        "$@" zsh $work/runner.zsh widget > $work/out 2> $work/err
    run_code=$?
    run_out=$(<$work/out)
    run_err=$(<$work/err)
}
function run_seat {
    HOME=$fixture_home MUSTER_STATE_HOME=$state PATH=$fake_bin:$PATH \
        "$@" zsh $work/runner.zsh widget astra > $work/out 2> $work/err
    run_code=$?
    run_out=$(<$work/out)
    run_err=$(<$work/err)
}
function check {
    typeset label=$1
    shift
    if "$@" >/dev/null; then print -r -- "ok: $label"
    else
        print -r -u2 -- "FAIL: $label (exit=$run_code stdout=$run_out stderr=$run_err)"
        (( failures++ ))
    fi
}
function succeeded { (( run_code == 0 )); }
function rejected { (( run_code != 0 )) && [[ -z $run_out && -n $run_err ]]; }
function equals { [[ $1 == $2 ]]; }

reset_state
run env
check 'cold adoption succeeds' succeeded
check 'fork receives the parent thread' equals "$(<$work/log/fork-parent)" parent-thread
check 'fork receives the current generic system prompt' jq -e \
    --arg prompt $'Generic system prompt.\n' \
    '.baseInstructions == $prompt and .model == "test-model" and
     .config.model_reasoning_effort == "high"' $work/log/fork-config.json
check 'fork retains the main developer instructions' jq -e \
    --arg instructions $'Widget developer instructions.\n' \
    '.developerInstructions == $instructions' $work/log/fork-config.json
check 'fork becomes the standing thread' equals "$(jq -r . $room/sid.json)" child-thread
check 'parent thread is preserved for recovery' \
    equals "$(jq -r . $room/sid.previous.json)" parent-thread
check 'installed prompt snapshot matches the source' \
    cmp $fixture_home/code/athenaeum/docs/system-prompt.md $room/system-prompt.md

reset_seat_state
run_seat env
check 'cold Astra adoption succeeds' succeeded
check 'Astra fork receives its parent thread' \
    equals "$(<$work/log/fork-parent)" astra-parent
check 'Astra fork receives the short system prompt and seat settings' jq -e \
    --arg prompt $'Generic system prompt.\n' \
    '.baseInstructions == $prompt and .model == "astra-model" and
     .config.model_reasoning_effort == "xhigh"' $work/log/fork-config.json
check 'Astra fork retains its developer instructions' jq -e \
    --arg instructions $'Astra developer instructions.\n' \
    '.developerInstructions == $instructions' $work/log/fork-config.json
check 'Astra fork becomes the standing thread' \
    equals "$(jq -r . $seat/sid.json)" child-thread
check 'Astra parent is preserved for recovery' \
    equals "$(jq -r . $seat/sid.previous.json)" astra-parent
check 'Astra prompt snapshot matches the source' \
    cmp $fixture_home/code/athenaeum/docs/system-prompt.md $seat/system-prompt.md

reset_seat_state
run_seat env FAKE_SEAT_ACTIVE=1
check 'running Astra popup is rejected' rejected
check 'popup refusal leaves the Astra thread unchanged' \
    equals "$(jq -r . $seat/sid.json)" astra-parent
check 'popup refusal does not fork' test ! -e $work/log/fork-config.json

reset_state
run env FAKE_TUI_ACTIVE=1
check 'running main TUI is rejected' rejected
check 'TUI refusal leaves the standing thread unchanged' \
    equals "$(jq -r . $room/sid.json)" parent-thread
check 'TUI refusal does not fork' test ! -e $work/log/fork-config.json

reset_state
run env FAKE_COLLABORATION_ACTIVE=1
check 'running collaboration popup is rejected' rejected
check 'collaboration refusal does not fork' test ! -e $work/log/fork-config.json

reset_state
run env FAKE_PARENT_STATUS=active
check 'non-idle parent is rejected' rejected
check 'non-idle parent does not fork' test ! -e $work/log/fork-config.json

reset_state
mkdir -p $state/codex/nudges/requests
print -r -- '{"thread":"parent-thread"}' > $state/codex/nudges/requests/request.json
run env
check 'queued nudge is rejected' rejected
check 'queued nudge does not fork' test ! -e $work/log/fork-config.json

reset_state
run env FAKE_FORK_FAILURE=1
check 'fork failure is reported' rejected
check 'fork failure preserves the parent SID' equals "$(jq -r . $room/sid.json)" parent-thread
check 'fork failure creates no recovery marker' test ! -e $room/sid.previous.json

reset_state
run env FAKE_CHILD_STATUS=active
check 'unverified child is rejected' rejected
check 'verification failure preserves the parent SID' \
    equals "$(jq -r . $room/sid.json)" parent-thread
check 'verification failure creates no recovery marker' test ! -e $room/sid.previous.json

if (( failures )); then
    print -r -u2 -- "codex-adopt-system-prompt: $failures assertion(s) failed"
    exit 1
fi
print -r -- 'codex-adopt-system-prompt: all assertions passed'
