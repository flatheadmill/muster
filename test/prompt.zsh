#!/usr/bin/env zsh

emulate -L zsh

typeset root=${ZSH_ARGZERO:A:h:h}
typeset zshctl=${ZSHCTL:-$(command -v zshctl)}
[[ -n $zshctl ]] || { print -u2 'prompt: zshctl not found'; exit 1; }
typeset work=$(mktemp -d ${TMPDIR:-/tmp}/muster-prompt.XXXXXX) || exit 1
trap 'rm -rf -- "$work"' EXIT
typeset fixture_home=$work/home
typeset athenaeum=$fixture_home/code/athenaeum
mkdir -p $athenaeum/docs
print -r -- 'system' > $athenaeum/docs/system-prompt.md
mkdir -p $athenaeum/projects/widget/system-prompts
print -r -- 'main instructions' > $athenaeum/projects/widget/system-prompts/main.md
print -r -- 'astra instructions' > $athenaeum/projects/widget/system-prompts/astra.md

integer failures=0 run_code=0
typeset run_out= run_err=
function run {
    HOME=$fixture_home ZSHCTL_HELP_TEXT=1 \
        $zshctl $root/bin/muster "$@" > $work/out 2> $work/err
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

run prompt base
check 'system prompt prints' succeeded
check 'system prompt is returned verbatim' equals $run_out system

run prompt base extra
check 'base positional arguments are rejected' rejected

run prompt seat --slug widget --seat main
check 'main seat prompt prints' succeeded
check 'main seat prompt is returned verbatim' equals "$run_out" 'main instructions'

run prompt seat --slug widget --seat astra
check 'named seat prompt prints' succeeded
check 'named seat prompt is returned verbatim' equals "$run_out" 'astra instructions'

run prompt seat --slug widget --seat absent
check 'missing optional seat prompt is silent and nonzero' \
    zsh -c '(( $1 != 0 )) && [[ -z $2 && -z $3 ]]' -- $run_code "$run_out" "$run_err"

ln -s main.md $athenaeum/projects/widget/system-prompts/link.md
run prompt seat --slug widget --seat link
check 'symbolic seat prompt is rejected' rejected

run prompt seat --slug widget
check 'seat name is required' rejected

run prompt seat --seat main
check 'seat slug is required' rejected

rm $athenaeum/docs/system-prompt.md
run prompt base
check 'missing system prompt is rejected' rejected

if (( failures )); then
    print -r -u2 -- "prompt: $failures checks failed"
    exit 1
fi
print -r -- 'prompt: all checks passed'
