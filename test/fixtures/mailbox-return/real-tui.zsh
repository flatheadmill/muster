#!/bin/zsh -f
# Attended test with real Codex, a private tmux terminal and a loopback model.
# Use a short writable parent outside the OS temp directory. The model only
# returns text; test/mailbox-return.zsh separately exercises the actual read.
emulate -L zsh
setopt pipefail no_bg_nice
umask 077
if [[ $1 == --parent ]]; then set -- "$3" "$1" "$2"; fi
if [[ $# != 3 || $1 != (idle|active|reconnect) || $2 != --parent || ! -d $3 ]]; then
    print -u2 "usage: ${0:t} idle|active|reconnect --parent DIR"
    exit 2
fi
mode=$1
typeset server="" model="" relay="" listener=""
repo=${0:A:h:h:h:h}
node=$(node -p process.execPath) || exit 1
root=$(mktemp -d "${3:A}/p18-XXXXXX") || exit 1
mailbox=$root/m
queue=$mailbox/codex/nudges
remote=unix://$root/app.sock
typeset -a isolated terminal
isolated=(env -i PATH="${node:h}:$PATH" HOME=$root CODEX_HOME=$root/codex
    TMPDIR=$root/tmp MUSTER_STATE_HOME=$mailbox LANG=en_US.UTF-8 TERM=xterm-256color
    HTTP_PROXY=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9
    ALL_PROXY=http://127.0.0.1:9 NO_PROXY=127.0.0.1,localhost)
terminal=("$isolated[@]" tmux -S "$root/tty.sock" -f /dev/null)
function stop {
    [[ -n $1 ]] || return 0
    kill -TERM "$1" 2>/dev/null || return 0
    for i in {1..40}; do
        kill -0 "$1" 2>/dev/null || break
        sleep 0.1
    done
    if kill -0 "$1" 2>/dev/null; then kill -KILL "$1" 2>/dev/null || :; fi
    wait "$1" 2>/dev/null || :
}
function cleanup {
    "$terminal[@]" kill-server 2>/dev/null
    stop "$relay"
    stop "$server"
    stop "$listener"
    stop "$model"
    cd /
    rm -rf -- "$root"
}
trap cleanup EXIT
trap 'exit 1' INT TERM HUP

# One conversation, one request at a time. Keep nc listening between HTTP
# connections. Read the exact body length in bytes, not Unicode characters.
function respond {
    setopt localoptions err_return
    local LC_ALL=C line body length users
    local data='event: response.created
data: {"type":"response.created","response":{"id":"r1"}}

event: response.output_item.done
data: {"type":"response.output_item.done","item":{"type":"message","id":"m1","role":"assistant","content":[{"type":"output_text","text":"Fixture received."}]}}

event: response.completed
data: {"type":"response.completed","response":{"id":"r1","usage":{"input_tokens":1,"output_tokens":1,"total_tokens":2}}}

'
    while IFS= read -r line; do
        length=0
        while IFS= read -r line && [[ $line != $'\r' ]]; do
            if [[ ${line:l} == content-length:* ]]; then
                length=${${line#*:}//[[:space:]]/}
            fi
        done
        if [[ $length != <1-> ]]; then
            printf 'HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n'
            continue
        fi
        read -r -u 0 -k "$length" body
        users=$(jq -c '[.input[]? | select(.role=="user") | .content[]? | objects | .text]' <<< "$body")
        print -r -- "$users" >> requests
        if jq -e 'index("hold-first-turn")' <<< "$users" >/dev/null; then
            for i in {1..250}; do [[ -e release ]] && break; sleep 0.1; done
        fi
        printf 'HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s' "${#data}" "$data"
    done
}

function await {
    local -i deadline=$((SECONDS + $1))
    shift
    until "$@"; do
        if (( SECONDS >= deadline )); then
            print -u2 "timed out waiting for $1"
            return 1
        fi
        sleep 0.1
    done
}
function nudge {
    "$isolated[@]" timeout 20 "$node" "$repo/bin/codex-nudge" --socket "$root/app.sock" "$@"
}
function listening { nc -z 127.0.0.1 "$port" 2>/dev/null; }
function ready { [[ -S app.sock ]] && nudge --initialize-only >/dev/null 2>&1; }
function launch {
    "$isolated[@]" codex app-server --listen "$remote" </dev/null >>server.log 2>&1 &
    server=$!
    await 15 ready
}
function messages {
    "$isolated[@]" timeout 20 "$repo/bin/muster" messages "$1" --slug workshop
}
function received {
    jq -se --arg text "$1" 'any(.[]; index($text) != null)' requests >/dev/null
}
function loaded {
    local state
    state=$(nudge --read-thread --thread "$thread" | jq -er '.status.type') || return 1
    [[ $state == "$1" || $state == "$2" ]]
}
function exercise {
    setopt localoptions err_return
    cd "$root"
    mkdir -p codex tmp pane/workshop m/codex/workshop
    local port=$((20000 + RANDOM)) thread cfg initial before
    local prompt='You have messages: `muster messages read --slug workshop`.'
    : > requests
    mkfifo incoming outgoing
    respond < incoming > outgoing &
    model=$!
    nc -4 -lk 127.0.0.1 "$port" > incoming < outgoing &
    listener=$!
    await 3 listening
    kill -0 "$listener"
    cat > codex/config.toml <<EOF
model_provider = "fixture"
model = "fixture"
approval_policy = "never"
sandbox_mode = "read-only"
check_for_update_on_startup = false
cli_auth_credentials_store = "file"
[model_providers.fixture]
name = "Local fixture"
base_url = "http://127.0.0.1:$port/v1"
wire_api = "responses"
requires_openai_auth = false
[projects.$(jq -Rn --arg dir "$root" '$dir')]
trust_level = "trusted"
[analytics]
enabled = false
[feedback]
enabled = false
EOF
    launch
    cfg=$(jq -cn --arg cwd "$root" '{model:"fixture",cwd:$cwd,approvalPolicy:"never",sandbox:"read-only"}')
    thread=$(nudge --start-thread --resume-config "$cfg" | jq -er .threadId)
    jq -Rn --arg id "$thread" '$id' > m/codex/workshop/sid.json
    initial=$prompt
    if [[ $mode == active ]]; then
        print -rn hold-first-turn | nudge --thread "$thread" --resume-config "$cfg" >/dev/null
        await 15 received hold-first-turn
    elif [[ $mode == reconnect ]]; then
        initial=baseline-before-upgrade
    fi
    "$terminal[@]" new-session -d -x 130 -y 42 -s fixture \
        codex resume --remote "$remote" "$thread" "$initial"
    if [[ $mode == active ]]; then
        sleep 2
        touch release
    fi
    await 14 received "$initial"
    "$terminal[@]" has-session -t fixture
    print "$mode: real resume prompt reached the fixture model"
    [[ $mode == reconnect ]] || return 0

    await 15 loaded idle
    before=$(wc -l < requests)
    stop "$server"
    server=''
    sleep 1
    # The relay consumes the failed nudge while the actual mail stays unread.
    "$isolated[@]" "$node" "$repo/bin/codex-nudge-relay" --control "$root/relay.sock" \
        --socket "$root/app.sock" --queue "$queue" </dev/null >>server.log 2>&1 &
    relay=$!
    await 15 test -S relay.sock
    print -rn 'fixture read instruction' | messages send >sent 2>warning
    jq -e '.status == "ok"' sent >/dev/null
    grep -q 'could not be nudged' warning
    [[ $(<warning) != *'remains queued'* && -d $queue/requests ]]
    local -a queued=("$queue"/requests/*.json(N))
    (( ! $#queued ))
    messages peek
    launch
    await 18 loaded idle active
    sleep 2
    "$terminal[@]" has-session -t fixture
    messages peek
    tail -n +$((before + 1)) requests | jq -se --arg text "$prompt" 'all(.[]; index($text) == null)' >/dev/null
    print 'surviving TUI reloaded without Muster; mailbox still unread; mailbox prompts: 0'
}
exercise
result=$?
if (( result )); then
    "$terminal[@]" capture-pane -p 2>/dev/null | tail -15 >&2
    tail -c 1200 server.log >&2
    [[ ! -f warning ]] || cat warning >&2
fi
exit $result
