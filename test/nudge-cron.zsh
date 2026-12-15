#!/usr/bin/env zsh

emulate -L zsh

typeset root=${ZSH_ARGZERO:A:h:h}
typeset zshctl=${ZSHCTL:-$(command -v zshctl)}
[[ -n $zshctl ]] || { print -ru2 -- 'nudge-cron: zshctl not found'; exit 1; }
typeset work=$(mktemp -d ${TMPDIR:-/tmp}/muster-nudge-cron.XXXXXX) || exit 1
trap 'rm -rf -- "$work"' EXIT
integer failures=0 run_code=0
typeset run_out run_err

function run {
    HOME=$work MUSTER_STATE_HOME=$work/state ZSHCTL_HELP_TEXT=1 \
        "$zshctl" "$root/bin/muster" nudge "$@" > $work/out 2> $work/err
    run_code=$?
    run_out=$(<$work/out)
    run_err=$(<$work/err)
}

function check {
    typeset label=$1
    shift
    if "$@" >/dev/null; then
        print -r -- "ok: $label"
    else
        print -ru2 -- "FAIL: $label (exit=$run_code stdout=$run_out stderr=$run_err)"
        (( failures++ ))
    fi
}

function normalized {
    (( run_code == 0 )) && [[ -z $run_err && $run_out == "$1" ]]
}

function expect {
    run cron "$1"
    check "$1" normalized "$2"
}

function rejected {
    (( run_code != 0 )) && [[ -z $run_out && $run_err == *"$1"* && $run_err == *"$2"* ]]
}

function reject {
    run cron "$1"
    check "reject $1" rejected "$2" "$3"
}

run --help
check 'parent advertises cron' grep -F 'Parse a five-field' $work/out
run cron --help
check 'leaf explains the day combiner' grep -F 'day_match' $work/out

# Compare the public JSON, including the member order and the expanded sets.
typeset all=$(jq -cn '{
    minute:[range(60)], hour:[range(24)], day_of_month:[range(1;32)],
    month:[range(1;13)], weekday:[range(7)], day_match:"and"
}')
expect '* * * * *' "$all"
expect '*/1 0-23 * 1-12 0-7' "$all"
typeset business=$(jq -c '.minute=[30] | .hour=[9] | .weekday=[1,2,3,4,5]' <<< "$all")
expect '30 9 * * 1-5' "$business"
expect $'  030\t09  *\t*  Fri,mOn-WED,2,4  ' "$business"
expect '0 0 1 1 0' \
    '{"minute":[0],"hour":[0],"day_of_month":[1],"month":[1],"weekday":[0],"day_match":"or"}'
expect '59 23 31 12 7' \
    '{"minute":[59],"hour":[23],"day_of_month":[31],"month":[12],"weekday":[0],"day_match":"or"}'
expect '30,5,09,05,2-4,2 8-10,0 1,15 Jan,Dec 5-7' \
    '{"minute":[2,3,4,5,9,30],"hour":[0,8,9,10],"day_of_month":[1,15],"month":[1,12],"weekday":[0,5,6],"day_match":"or"}'
expect '*/15 9-17/2 8-10/2 FEB-DEC/5 1-7/2' \
    '{"minute":[0,15,30,45],"hour":[9,11,13,15,17],"day_of_month":[8,10],"month":[2,7,12],"weekday":[0,1,3,5],"day_match":"or"}'
expect '1-2/10 */23 */10 */4 */3' \
    '{"minute":[1],"hour":[0,23],"day_of_month":[1,11,21,31],"month":[1,5,9],"weekday":[0,3,6],"day_match":"and"}'

for sunday in 0 7 7-7 0,7 7,0,Sun; do
    expect "0 8 1-7 1 $sunday" \
        '{"minute":[0],"hour":[8],"day_of_month":[1,2,3,4,5,6,7],"month":[1],"weekday":[0],"day_match":"or"}'
done

# Same expanded sets, different dates: cron remembers a leading star.
typeset odd=$(jq -c '.day_of_month=[range(1;32;2)] | .weekday=[1]' <<< "$business")
expect '30 9 */2 * Mon' "$odd"
expect '30 9 1-31/2 * Mon' "$(jq -c '.day_match="or"' <<< "$odd")"
expect '30 9 1-31 * 1-5' "$(jq -c '.day_match="or"' <<< "$business")"
expect '30 9 1-7 * */7' "$(jq -c '.day_of_month=[range(1;8)] | .weekday=[0]' <<< "$business")"
expect '0 0 31 2 *' \
    '{"minute":[0],"hour":[0],"day_of_month":[31],"month":[2],"weekday":[0,1,2,3,4,5,6],"day_match":"and"}'

run cron
check 'missing expression' rejected 'usage:' 'muster nudge cron'
run cron '0 0 * * *' extra
check 'extra argument' rejected 'usage:' 'muster nudge cron'
run cron 0 0 '*' '*' '*'
check 'five arguments are not one expression' rejected 'usage:' 'muster nudge cron'
run cron --bogus
check 'unknown option fails' rejected 'unknown' 'bogus'
reject '' 'five cron fields' 'got 0'
reject '@daily' 'five cron fields' '@daily'
reject '1 2 3 4' 'five cron fields' 'got 4'
reject '1 2 3 4 5 6' 'five cron fields' 'got 6'
reject $'1 2 3 4\n5' 'five cron fields' 'got 4'
reject ',1 * * * *' minute ',1'
reject '1,,2 * * * *' minute '1,,2'
reject '0 1, * * *' hour '1,'
reject '-1 * * * *' minute '-1'
reject '60 * * * *' minute 60
reject '0 24 * * *' hour 24
reject '0 0 0 * *' day-of-month 0
reject '0 0 32 * *' day-of-month 32
reject '0 0 1 0 *' month 0
reject '0 0 1 13 *' month 13
reject '0 0 1 1 8' weekday 8
reject '0 0 1 1 7-0' weekday 7-0
reject '0 0 * DEC-JAN *' month DEC-JAN
reject '0-60/59 * * * *' minute 0-60/59
reject '*/0 * * * *' minute '*/0'
reject '0 1-7/000 * * *' hour 1-7/000
reject '0 5/2 * * *' hour 5/2
reject '0 0 */ * *' day-of-month '*/'
reject '*/3/2 * * * *' minute '*/3/2'
reject '0 0 * * */-2' weekday '*/-2'
reject '0 1- * * *' hour '1-'
reject '0 1--2 * * *' hour '1--2'
reject '0 1-2-3 * * *' hour '1-2-3'
reject '0 0 * Jax *' month Jax
reject '0 0 ? * *' day-of-month '?'
reject '0 0 L * *' day-of-month L
reject '0 0 * * 1#2' weekday '1#2'
reject '1~2 * * * *' minute '1~2'
reject '1+1 * * * *' minute '1+1'
reject '0 0 1 1 1-2/3+4' weekday '1-2/3+4'
reject '18446744073709551616 * * * *' minute 18446744073709551616
check 'parsing never creates scheduler state' test ! -e $work/state

if (( failures )); then
    print -ru2 -- "nudge-cron: $failures checks failed"
    exit 1
fi
print -r -- 'nudge-cron: all checks passed'
