#!/usr/bin/env zsh

emulate -L zsh
setopt err_exit pipe_fail no_bg_nice
typeset root=${ZSH_ARGZERO:A:h:h} work
work=$(mktemp -d ${TMPDIR:-/tmp}/muster-nudge.XXXXXX)
work=${work:A}
trap 'rm -rf -- "$work"' EXIT
export HOME=$work/home MUSTER_STATE_HOME="$work/state & time" TZ=UTC
typeset state=$MUSTER_STATE_HOME/nudge room=$MUSTER_STATE_HOME/codex/widget
typeset seat=$room/seats/astra cli=$work/bin/muster record=$state/review.json
mkdir -p "$HOME" "$seat" "$work/bin" "$work/share"
print -r -- '"main-thread"' > "$room/sid.json"
print -r -- '"seat-thread"' > "$seat/sid.json"
print -r -- '{"address":"widget-astra","model":"test-seat","effort":"high"}' > "$seat/config.json"

# Keep the real dispatcher, parser, Codex configuration and stdin boundary.
# Replace only the clock, the RPC executable and launchctl in a private copy.
cp "$root/bin/muster" "$cli"
cp -R "$root/share/muster" "$work/share/"
cat >> "$work/share/muster/commands/nudge/command.zsh" <<'EOF'
function muster_nudge_now {
    zmodload zsh/datetime
    REPLY=$TEST_MINUTE
}
EOF
cat > "$work/bin/codex-nudge" <<'EOF'
#!/bin/zsh -f
set -e
typeset thread config mode=start
while (( $# )); do
    case $1 in
        (--socket) [[ $2 == "$MUSTER_STATE_HOME/codex/app-server.sock" ]]; shift 2 ;;
        (--thread) thread=$2; shift 2 ;;
        (--resume-config) config=$2; shift 2 ;;
        (--read-thread) mode=read; shift ;;
        (*) exit 98 ;;
    esac
done
if [[ $mode == read ]]; then
    [[ ${TEST_STATUS:-} != down ]] || exit 1
    jq -cn --arg threadId "$thread" --arg type "${TEST_STATUS:-idle}" \
        '{$threadId, status:{$type}}'
    exit 0
fi
print -r -- "$thread" >> "$HOME/starts"
print -r -- "$config" > "$HOME/config"
cat > "$HOME/sent"
case ${TEST_RESULT:-} in
    (fail) exit 1 ;;
    (bad) print -r -- '{"threadId":"other","turnId":"wrong"}'; exit 0 ;;
    (hold)
        touch "$HOME/held"
        for attempt in {1..200}; do
            [[ ! -f $HOME/held ]] && break
            sleep 0.05
        done
        ;;
esac
jq -cn --arg threadId "$thread" '{$threadId, turnId:"turn-id", status:"inProgress"}'
EOF
cat > "$work/bin/launchctl" <<'EOF'
#!/bin/zsh -f
case $1 in
    (print) [[ -f $HOME/loaded ]] ;;
    (bootstrap) print -r -- "$3" >> "$HOME/loaded" ;;
    (*) exit 98 ;;
esac
EOF
chmod +x "$work/bin/"*
typeset dispatcher=${ZSHCTL:-$(command -v zshctl)}
ln -s "$dispatcher" "$work/bin/zshctl"
export PATH="$work/bin:$PATH"
export TEST_MINUTE=1767605340
typeset prompt=$work/prompt
printf '  Héllo\t"\\n"\r\n-- $USER $(false)\n\n' > "$prompt"
touch "$HOME/starts"
function run {
    "$cli" nudge "$@" < "$prompt" > "$work/out"
}
function reject {
    if run "$@" 2> "$work/error"; then
        print -ru2 -- "expected rejection: $*"
        exit 1
    fi
}
function create {
    run create --name review --slug widget --cron "$1" "${@:2}"
}
function expect {
    jq -e "$1" "$record" >/dev/null || {
        print -ru2 -- "expected $1 in $(<"$record")"
        exit 1
    }
}
function starts {
    [[ $(wc -l < "$HOME/starts") -eq $1 ]] || {
        print -ru2 -- "expected $1 starts: $(<"$HOME/starts")"
        exit 1
    }
}
function reset {
    run remove --name review
    : > "$HOME/starts"
}

run list
[[ $(<"$work/out") == '[]' ]]
reject create --name ../outside --slug widget --cron '* * * * *'
reject create --name review --slug widget --cron '60 0 * * *'
reject create --name review --slug missing --cron '* * * * *'
reject create --name review --slug widget --seat absent --cron '* * * * *'
reject create --name review --slug widget --cron '* * * * *' --unknown
typeset original=$prompt
prompt=$work/invalid
printf '\377' > "$prompt"
reject create --name review --slug widget --cron '* * * * *'
printf ' \n\t' > "$prompt"
reject create --name review --slug widget --cron '* * * * *'
prompt=$original
[[ ! -e $record ]]
create '* * * * *' --seat astra
reject create --name review --slug widget --cron '0 0 * * *'
run show --name review
jq -ej .prompt "$work/out" | cmp - "$prompt"
expect '.thread == "seat-thread" and .seat == "astra" and .cursor == 1767605340'
[[ $(ls -ld "$record") == -rw-------* ]]
run list
jq -e 'length == 1 and (.[0] | .name == "review" and (has("prompt") | not))' "$work/out" >/dev/null
run tick
starts 0
[[ -f $state/heartbeat ]]
print 'ok: private exact prompt, identity, validation, no firing on creation'

(( TEST_MINUTE += 480 * 60 ))
run tick
run tick
starts 1
cmp "$HOME/sent" "$prompt"
[[ $(<"$HOME/starts") == seat-thread && ! -e $MUSTER_STATE_HOME/codex/nudges ]]
jq -e '.model == "test-seat" and .config.model_reasoning_effort == "high"' "$HOME/config" >/dev/null
expect '.coalesced == 479 and .last_coalesced.first == 1767605400 and
    .last_coalesced.last == .cursor - 60 and .pending == null and
    .last.minute == .cursor and .last.turn == "turn-id"'
(( TEST_MINUTE -= 60 ))
run tick
starts 1
print 'ok: eight hours coalesce to one direct turn, no replay on repeat or rollback'
reset

# 5 Jan 2026: odd Monday. 7 Jan: odd Wednesday. 12 Jan: even Monday.
TEST_MINUTE=1767605340
create '30 9 */2 Jan Mon'
run create --name either --slug widget --cron '30 9 1-31/2 Jan Mon'
TEST_MINUTE=1767605400
run tick
starts 2
TEST_MINUTE=1767778200
run tick
starts 3
expect '.last.minute == 1767605400'
TEST_MINUTE=1768210200
run tick
starts 4
expect '.last.minute == 1767605400 and .cursor == 1768210200'
jq -e '.last.minute == 1768210200 and .coalesced == 2' "$state/either.json" >/dev/null
run remove --name either
reset
print 'ok: same expanded dates, different AND and OR firing sets'

TZ=America/Chicago
TEST_MINUTE=1793514540
create '30 1 * Nov 7'
TEST_MINUTE=1793514600
run tick
TEST_MINUTE=1793518200
run tick
starts 2
reset
TEST_MINUTE=1772956740
create '30 2 * Mar Sun'
TEST_MINUTE=1772958600
run tick
starts 0
reset
TZ=UTC
print 'ok: repeated fall hour has two instants, nonexistent spring minutes have none'

create '* * * * *'
(( TEST_MINUTE += 8 * 86400 ))
run tick
starts 0
expect '.pending.state == "waiting" and .coalesced == 10079'
TEST_STATUS=down reject tick
TEST_STATUS=active reject tick
print -r -- '"another-thread"' > "$room/sid.json"
reject tick
starts 0
expect '.pending.state == "waiting" and .coalesced == 11519'
print -r -- '"main-thread"' > "$room/sid.json"
(( TEST_MINUTE += 60 ))
TEST_STATUS=notLoaded run tick
expect '.pending == null and .coalesced == 11520 and .last.minute == .cursor'
starts 1
reset
print 'ok: long scans do not drain stale turns; unavailable, busy and replaced threads wait'

create '* * * * *'
(( TEST_MINUTE += 60 ))
TEST_RESULT=fail reject tick
expect '.pending.state == "uncertain" and .pending.minute == .cursor'
typeset uncertain=$TEST_MINUTE
run create --name second --slug widget --seat astra --cron '* * * * *'
(( TEST_MINUTE += 120 ))
reject tick
starts 2
[[ $(tail -1 "$HOME/starts") == seat-thread ]]
run remove --name second
reject resolve --name review --minute "$TEST_MINUTE" --accepted
run resolve --name review --minute "$uncertain" --accepted
TEST_RESULT=bad reject tick
expect '.resolution.state == "accepted" and .pending.state == "uncertain" and .coalesced == 1'
reject tick
starts 3
run resolve --name review --minute "$TEST_MINUTE" --missed
run tick
starts 3
reset
print 'ok: failures and invalid receipts quarantine only their schedule until reconciliation'

create '* * * * *'
(( TEST_MINUTE += 60 ))
TEST_RESULT=hold run tick &
integer worker=$! attempt
for attempt in {1..200}; do
    [[ ! -f $HOME/held ]] || break
    sleep 0.05
done
[[ -f $HOME/held ]]
expect '.pending.state == "uncertain"'
reject tick
reject remove --name review
rm "$HOME/held"
wait $worker
starts 1
# Even a corrupted waiting marker cannot replay an acknowledged minute.
jq '.pending = {state:"waiting", minute:.last.minute}' "$record" > "$work/changed"
mv "$work/changed" "$record"
reject tick
starts 1
reset
ln -s "$prompt" "$record"
reject remove --name review
reject tick
rm "$record"
print -r -- '{"version":1}' > "$record"
reject tick
starts 0
reset
print 'ok: claim precedes RPC, competing tick excluded, bad state fails closed'

if [[ $OSTYPE == darwin* ]]; then
    run install
    run install
    typeset plist=$HOME/Library/LaunchAgents/com.flatheadmill.muster.nudge.plist
    [[ $(<"$HOME/loaded") == "$plist" ]]
    plutil -convert json -o - "$plist" | jq -e --arg cli "$cli" --arg root "$MUSTER_STATE_HOME" '
        .ProgramArguments == [$cli,"nudge","tick"] and .RunAtLoad and
        .EnvironmentVariables.MUSTER_STATE_HOME == $root and
        .StartCalendarInterval == [range(60) | {Minute:.}]
    ' >/dev/null
    print -r -- 'unrelated' > "$plist"
    reject install
    [[ $(<"$plist") == unrelated ]]
    print 'ok: one idempotent per-user calendar timer; conflicting plist preserved'
fi
print 'nudge: all assertions passed'
