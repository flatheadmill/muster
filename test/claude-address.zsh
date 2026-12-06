#!/usr/bin/env zsh

emulate -L zsh
typeset root=${ZSH_ARGZERO:A:h:h} zshctl=${ZSHCTL:-$(command -v zshctl)}
typeset work=$(mktemp -d ${TMPDIR:-/tmp}/muster-claude-address.XXXXXX) || exit 1
trap 'rm -rf -- "$work"' EXIT
typeset fixture_home=$work/home state=$work/state fake_bin=$work/bin
typeset sid=aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa
typeset run_out= run_err= transcript=
integer run_code=0 failures=0
mkdir -p $fake_bin
export MUSTER_TEST_ROOT=$root MUSTER_TEST_WORK=$work

cat > $fake_bin/tmux <<'EOF'
#!/usr/bin/env zsh
typeset server=default
if [[ $1 == -L ]]; then server=$2; shift 2; fi
if [[ -n $MUSTER_TEST_TMUX_ERROR ]]; then print -ru2 -- "$MUSTER_TEST_TMUX_ERROR"; exit 1; fi
case $1 in
    (list-sessions) cat "$MUSTER_TEST_WORK/sessions" ;;
    (has-session)
        if [[ $server == muster-claude ]] && grep -qxF -- "${${@: -1}#=}" "$MUSTER_TEST_WORK/sessions"; then exit 0; fi
        print -ru2 -- "can't find session: ${${@: -1}#=}"
        exit 1 ;;
    (display-message) print -r -- fixture-client ;;
    (show-environment) exit 1 ;;
    (start-server) jq -cn --arg server "$server" --args '{server:$server,args:$ARGS.positional}' -- "$@" >> "$MUSTER_TEST_WORK/launches" ;;
    (list-panes|list-windows|display-popup|set-option|unbind-key|bind-key|set-environment) ;;
    (*) print -ru2 -- "unexpected tmux invocation: $*"; exit 98 ;;
esac
EOF
cat > $fake_bin/mv <<'EOF'
#!/usr/bin/env zsh
/bin/mv "$@" || exit $?
[[ ${MUSTER_TEST_FAIL_MOVE:-} != ${${@: -1}:t} ]] || exit 86
EOF
cat > $fake_bin/stat <<'EOF'
#!/usr/bin/env zsh
if [[ $MUSTER_TEST_CROSS_DEVICE == 1 && ${${@: -1}:t} == widget-claude ]]; then print 999999; exit; fi
exec /usr/bin/stat "$@"
EOF
cat > $fake_bin/timeout <<'EOF'
#!/bin/sh
shift
exec "$@"
EOF
cat > $fake_bin/fswatch <<'EOF'
#!/bin/sh
echo 'unexpected watcher' >&2
exit 98
EOF
cat > $fake_bin/claude <<'EOF'
#!/bin/sh
echo 'unexpected Claude process' >&2
exit 98
EOF
chmod +x $fake_bin/*
cat > $work/launch.zsh <<'EOF'
emulate -L zsh
typeset -A zshctl
source "$MUSTER_TEST_ROOT/bin/muster"
function abend { printf "$1\n" "${@:2}" >&2; exit 1; }
function muster_claude_project_configure { print configured >> "$MUSTER_TEST_WORK/configured"; }
muster_claude_run "$1" widget
EOF

function reset_case {
    rm -rf -- $fixture_home $state
    mkdir -p $fixture_home/pane/{widget,spare,orphan} $state/claude/{widget,spare}
    print -r -- $sid > $state/claude/widget/sid
    print -r -- $sid > $state/claude/spare/sid
    mkdir -p $state/messages/widget-claude/{.inbox,.outbox}
    print -r -- old > $state/messages/widget-claude/.inbox/001
    print -r -- unread > $state/messages/widget-claude/.inbox/002
    print -r -- 'Window: widget-claude' > $state/messages/widget-claude/.outbox/003
    print -r -- 001 > $state/messages/widget-claude/.read
    print -r -- 002 > $state/messages/widget-claude/.waited
    print -r -- companion > $state/messages/widget-claude/.unknown
    typeset pane=$fixture_home/pane/widget
    pane=${pane:A}
    transcript=$fixture_home/.claude/projects/${pane//\//-}/$sid.jsonl
    mkdir -p ${transcript:h}
    print -r -- '{"original":"transcript"}' > $transcript
    : > $work/sessions
    : > $work/launches
    : > $work/configured
}
function run {
    HOME=$fixture_home MUSTER_STATE_HOME=$state XDG_CONFIG_HOME=$fixture_home/.config \
        CLAUDE_CONFIG_DIR=$fixture_home/.claude MUSTER_MESSAGES_SSH= \
        TMUX=fixture PATH=$fake_bin:$PATH ZSHCTL_HELP_TEXT=1 \
        "$@" > $work/out 2> $work/err
    run_code=$?
    run_out=$(<$work/out)
    run_err=$(<$work/err)
}
function cli { run "$zshctl" "$root/bin/muster" "$@"; }
function check {
    typeset description=$1
    shift
    if "$@" >/dev/null; then print -r -- "ok: $description"
    else print -ru2 -- "FAIL: $description (exit=$run_code; out=$run_out; err=$run_err)"; (( failures++ )); fi
}
function ok { (( run_code == 0 )); }
function refused { (( run_code != 0 )) && [[ $run_err == *$1* ]]; }

reset_case
cp -R $state/messages/widget-claude $work/original-mail
cp $transcript $work/original-transcript
cp $state/claude/widget/sid $work/original-sid
print -r -- widget-claude > $work/sessions
cli claude migrate-address --dry-run
check 'dry-run reports running participants without changing state' ok
check 'manifest includes UUID-only registration and missing transcript' jq -e \
    '.cold == false and .active_sessions == ["widget-claude"] and (.participants|length == 2) and any(.participants[]; .window == "spare" and .mailbox.action == "absent" and .transcript_exists == false)' $work/out
check 'dry-run preserves old mailbox bytes' diff -r $work/original-mail $state/messages/widget-claude
check 'dry-run creates no destination' test ! -e $state/messages/widget-opus
cli claude migrate-address
check 'migration refuses a detached legacy session' refused 'stop Claude/Opus'
print -r -- widget-opus > $work/sessions
cli claude migrate-address
check 'migration also refuses a new-name session' refused 'stop Claude/Opus'
: > $work/sessions
mkdir -p $state/messages/orphan-claude/.inbox
print orphan > $state/messages/orphan-claude/.inbox/004
cli claude migrate-address
check 'cold all-window conversion succeeds' ok
check 'whole mailbox and cursors survive' diff -r $work/original-mail $state/messages/widget-opus
check 'UUID file survives byte for byte' cmp $work/original-sid $state/claude/widget/sid
check 'transcript survives byte for byte' cmp $work/original-transcript $transcript
check 'mailbox-only window is converted' test -f $state/messages/orphan-opus/.inbox/004
check 'mailbox-only window does not acquire a UUID' test ! -e $state/claude/orphan/sid
check 'UUID-only window does not acquire a mailbox' test ! -e $state/messages/spare-opus
cli claude migrate-address
check 'rerunning completed conversion is harmless' ok
check 'repeat preflight reports present mail' jq -e 'any(.participants[]; .window == "widget" and .mailbox.action == "present")' $work/out
cli windows --json
check 'inventory retains Claude harness and state namespace' jq -e 'any(.[]; .address == "widget-opus" and .harness == "claude") and all(.[]; .address != "widget-claude")' $work/out

for operation in read listen peek transcript; do
    cli messages $operation --slug widget-claude
    check "retired $operation names the replacement" refused 'use widget-opus'
    check "retired $operation creates no mailbox" test ! -e $state/messages/widget-claude
done
print payload | cli messages send --slug widget-claude --from orphan
check 'retired recipient refuses before sender outbox creation' refused 'use widget-opus'
check 'retired recipient has no sender side effect' test ! -e $state/messages/orphan
print payload | cli messages send --slug orphan-fable --from widget-claude
check 'retired sender refuses before recipient creation' refused 'use widget-opus'
check 'retired sender has no delivery side effect' test ! -e $state/messages/orphan-fable
cli messages read --slug widget-opus
check 'unread message is retained across cutover' ok
check 'only the unread message is delivered' test "$run_out" = $'--- message 002 ---\nunread'
run zsh $work/launch.zsh claude
check 'cold launch succeeds with saved identity' ok
check 'launch resumes UUID under new address on existing server' jq -es --arg sid $sid \
    'any(.[]; .server == "muster-claude" and (.args|index("MUSTER_SLUG=widget-opus")) != null and (.args|index("--resume")) != null and (.args|index($sid)) != null)' $work/launches
check 'launch does not replace UUID' cmp $work/original-sid $state/claude/widget/sid

reset_case
print -r -- widget-claude > $work/sessions
run zsh $work/launch.zsh claude
check 'launcher refuses a second writer on the legacy UUID' refused 'stop the legacy Claude session'
check 'legacy launch refusal precedes configuration changes' test ! -s $work/configured
check 'legacy launch refusal starts no private process' test ! -s $work/launches
: > $work/sessions
run zsh $work/launch.zsh claude
check 'launcher refuses unmigrated mail' refused 'legacy mailbox remains'
cli messages read --slug widget-opus
check 'new-address access cannot bypass unmigrated mail' refused 'legacy mailbox remains'
check 'new-address refusal creates no collision' test ! -e $state/messages/widget-opus
mkdir -p $state/fable/widget
print -r -- $sid > $state/fable/widget/sid
run zsh $work/launch.zsh fable
check 'Fable can launch while Opus mail awaits migration' ok
check 'Fable keeps its address and model' jq -es \
    'any(.[]; (.args|index("MUSTER_SLUG=widget-fable")) != null and (.args|index("fable[1m]")) != null)' $work/launches

reset_case
mkdir -p $state/messages/spare-claude $state/messages/spare-opus
cli claude migrate-address
check 'even empty destination collisions refuse the whole preflight' refused 'destination mailbox already exists'
check 'collision preflight moves nothing' test -d $state/messages/widget-claude
reset_case
ln -s $work/original-mail $state/messages/widget-opus
cli claude migrate-address
check 'symlink destination is refused' refused 'ordinary readable directory'
reset_case
MUSTER_TEST_CROSS_DEVICE=1 cli claude migrate-address
check 'cross-filesystem move is refused before mutation' refused 'same-filesystem'
check 'cross-device refusal preserves source' test -d $state/messages/widget-claude
reset_case
mkdir -p $state/messages/zeta-claude/.inbox
print -r -- remaining > $state/messages/zeta-claude/.inbox/005
MUSTER_TEST_FAIL_MOVE=widget-opus cli claude migrate-address
check 'failure after a completed rename is reported' refused 'mailbox move failed'
check 'completed rename stays intact after interruption' diff -r $work/original-mail $state/messages/widget-opus
run zsh $work/launch.zsh claude
check 'already-moved window cannot launch during partial conversion' refused 'finish the all-window Claude address migration'
check 'partial conversion launch refusal starts no process' test ! -s $work/launches
cli claude migrate-address
check 'rerun recovers without a phase file' ok
check 'recovery converts the remaining window' test -f $state/messages/zeta-opus/.inbox/005
check 'recovery keeps the UUID' cmp $work/original-sid $state/claude/widget/sid
run zsh $work/launch.zsh claude
check 'launch resumes after the all-window conversion finishes' ok
reset_case
print invalid > $state/claude/spare/sid
cli claude migrate-address --dry-run
check 'bad UUID fails preflight without generating a replacement' refused 'invalid Claude session ID'
reset_case
mkdir -p $state/codex/widget/seats/opus
print -r -- '{"address":"widget-opus","model":"test","effort":"high"}' > $state/codex/widget/seats/opus/config.json
cli claude migrate-address
check 'existing Codex ownership is never absorbed' refused 'owned by a Codex seat'
reset_case
for seat in claude opus; do
    cli codex create --slug widget --seat $seat --effort high
    check "new Codex $seat seat is reserved before startup" refused 'reserved participant seat'
done
mkdir -p $fixture_home/.config/muster
print -r -- 'MUSTER_MESSAGES_SSH=elsewhere' > $fixture_home/.config/muster/messages.zsh
cli claude migrate-address
check 'remote storage is refused instead of moving local lookalikes' refused 'requires local message storage'
reset_case
MUSTER_TEST_TMUX_ERROR='permission denied' cli claude migrate-address --dry-run
check 'tmux inspection failure is not mistaken for coldness' refused 'cannot inspect Claude private sessions'
rm -rf $state/messages/widget-claude
for participant in widget-claude widget-opus new-claude new-opus; do
    print -r -- $participant > $work/sessions
    cli rename --slug widget --to new --dry-run
    check "window rename checks $participant" refused "participant session exists: $participant"
done

(( failures == 0 )) || { print -ru2 -- "claude-address: $failures failure(s)"; exit 1; }
print -r -- 'claude-address: all assertions passed'
