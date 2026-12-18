#!/usr/bin/env zsh

emulate -L zsh
typeset root=${ZSH_ARGZERO:A:h:h} zshctl=${ZSHCTL:-$(command -v zshctl)}
typeset work=$(mktemp -d ${TMPDIR:-/tmp}/muster-tap.XXXXXX) || exit 1
trap 'rm -rf -- "$work"' EXIT
typeset fake_bin=$work/bin run_out run_err
integer failures=0 run_code=0
mkdir -p $fake_bin
export MUSTER_TEST_WORK=$work

cat > $fake_bin/terminal-notifier <<'EOF'
#!/usr/bin/env zsh
jq -cn --args '$ARGS.positional' -- "$@" >> $MUSTER_TEST_WORK/notifications
EOF
cat > $fake_bin/tmux <<'EOF'
#!/usr/bin/env zsh
print -r -- "$*" >> $MUSTER_TEST_WORK/tmux
[[ $1 == run-shell && $# == 2 ]] || exit 97
[[ ! -e $MUSTER_TEST_WORK/tmux-fails ]] || exit 42
typeset command=${2//\#\#/\#}
sh -c "$command"
EOF
chmod +x $fake_bin/*

function cli {
    typeset tmux=$1
    if [[ $tmux == unset ]]; then
        env -u TMUX HOME=$work PATH=$fake_bin:$PATH ZSHCTL_HELP_TEXT=1 \
            "$zshctl" "$root/bin/muster" tap --slug widget "$MUSTER_TEST_MESSAGE" \
            > $work/out 2> $work/err
    else
        env TMUX=$tmux HOME=$work PATH=$fake_bin:$PATH ZSHCTL_HELP_TEXT=1 \
            "$zshctl" "$root/bin/muster" tap --slug widget "$MUSTER_TEST_MESSAGE" \
            > $work/out 2> $work/err
    fi
    run_code=$?
    run_out=$(<$work/out)
    run_err=$(<$work/err)
}
function check {
    typeset description=$1
    shift
    if "$@" >/dev/null; then print -r -- "ok: $description"
    else print -ru2 -- "FAIL: $description (exit=$run_code; out=$run_out; err=$run_err)"; (( failures++ )); fi
}

MUSTER_TEST_MESSAGE=$'Review Alan'\''s ##{window_name}.\n$(touch /tmp/muster-tap-injection)'
rm -f /tmp/muster-tap-injection
cli fixture
check 'sandboxed tmux tap succeeds' test $run_code -eq 0
check 'tmux runs the notifier rather than the sandboxed client' grep -q '^run-shell ' $work/tmux
check 'message, title and sound survive both shells verbatim' jq -e --arg message "$MUSTER_TEST_MESSAGE" '
    . == ["-message", $message, "-title", "Muster: widget", "-sound", "Funk"]
' $work/notifications
check 'message content is not executed' test ! -e /tmp/muster-tap-injection

: > $work/notifications
cli unset
check 'tap outside tmux succeeds directly' test $run_code -eq 0
check 'direct invocation preserves the notification' jq -e --arg message "$MUSTER_TEST_MESSAGE" '
    . == ["-message", $message, "-title", "Muster: widget", "-sound", "Funk"]
' $work/notifications

touch $work/tmux-fails
cli fixture
check 'tmux delivery failure is reported' test $run_code -ne 0
check 'tmux delivery failure is not silent' test "$run_err" = 'fatal: unable to send desktop notification through tmux'

MUSTER_TEST_MESSAGE=hello
cli fixture
check 'failed tmux test remains failed while marker exists' test $run_code -ne 0
rm $work/tmux-fails
env HOME=$work PATH=$fake_bin:$PATH ZSHCTL_HELP_TEXT=1 TMUX=fixture \
    "$zshctl" "$root/bin/muster" tap --slug '../widget' hello \
    > $work/out 2> $work/err
run_code=$?
run_err=$(<$work/err)
check 'invalid slug is rejected before delivery' test $run_code -ne 0

(( failures == 0 )) || exit 1
print -r -- 'tap: all assertions passed'
