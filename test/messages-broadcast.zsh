#!/usr/bin/env zsh

emulate -L zsh
setopt extendedglob

typeset root=${ZSH_ARGZERO:A:h:h}
typeset zshctl=${ZSHCTL:-$(command -v zshctl)}
[[ -n $zshctl ]] \
    || { print -r -u 2 -- 'messages-broadcast: zshctl not found; set ZSHCTL'; exit 1; }

typeset work
work=$(mktemp -d ${TMPDIR:-/tmp}/muster-messages-broadcast.XXXXXX) || exit 1
trap "rm -rf ${(q)work}" EXIT HUP INT TERM

typeset home=$work/home state=$work/state fake_bin=$work/bin
typeset calls=$work/calls stdout_file=$work/stdout stderr_file=$work/stderr
mkdir -p \
    $home/.config/muster \
    $home/pane/{adjutant,alpha,beta} \
    $state/codex/{adjutant,alpha,beta} \
    $state/codex/alpha/seats/sol \
    $state/fable/alpha \
    $fake_bin

for slug in adjutant alpha beta; do
    print -r -- '"thread-'$slug'"' > $state/codex/$slug/sid.json
done
print -r -- '"thread-alpha-sol"' > $state/codex/alpha/seats/sol/sid.json
jq -n \
    --arg address alpha-sol \
    --arg model gpt-test \
    --arg effort high \
    '{address:$address, model:$model, effort:$effort}' \
    > $state/codex/alpha/seats/sol/config.json
print -r -- 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa' > $state/fable/alpha/sid

cat > $home/.config/muster/messages.zsh <<'EOF'
MUSTER_MESSAGES_SSH=fixture
EOF

cat > $fake_bin/ssh <<'EOF'
#!/bin/sh
payload=$(cat) || exit 1
printf '%s\n' "$payload" >> "$MUSTER_TEST_CALLS"
printf '%s\n' '{"status":"ok","file":"fixture"}'
EOF
chmod +x $fake_bin/ssh
export MUSTER_TEST_CALLS=$calls
: > $calls

integer failures=0
function pass { print -r -- "ok: $1"; }
function fail { print -r -u 2 -- "FAIL: $1"; (( failures++ )); }
function check {
    typeset name=$1
    shift
    if "$@"; then pass "$name"; else fail "$name"; fi
}

print -r -- 'Write arguments if this window has earned them.' |
    HOME=$home MUSTER_STATE_HOME=$state PATH=$fake_bin:$PATH \
    $zshctl $root/bin/muster messages broadcast --from adjutant \
    > $stdout_file 2> $stderr_file
integer result=$?
if (( result != 0 )); then
    print -r -u2 -- "broadcast stderr: $(<$stderr_file)"
    print -r -u2 -- "broadcast stdout: $(<$stdout_file)"
fi

check 'broadcast succeeds' test $result -eq 0
check 'broadcast emits no diagnostics' test ! -s $stderr_file
check 'broadcast sends exactly two messages' test "$(wc -l < $calls)" -eq 2
check 'broadcast selects only other primary Codex windows' \
    jq -es 'map(.slug) == ["alpha", "beta"]' $calls
check 'broadcast preserves sender and message' \
    jq -es 'all(.[]; .from == "adjutant" and .message == "Write arguments if this window has earned them.")' $calls
check 'broadcast reports delivered recipients' \
    jq -e '. == {status:"ok", delivered:["alpha","beta"], failed:[]}' $stdout_file

(( failures == 0 )) \
    || { print -r -u 2 -- "messages-broadcast: $failures failure(s)"; exit 1; }
print -r -- 'messages-broadcast: all assertions passed'
