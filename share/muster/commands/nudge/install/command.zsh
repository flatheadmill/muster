function :help:nudge:install {
    help=$(<${functions_source[:help:nudge:install]:A:h}/help.md)
}

function :args:nudge:install {
    typeset parsed
    parsed=$(args -bx h,help -- "$@") || return
    eval "$parsed"
}

function :execute:nudge:install {
    (( ! $# )) || abend 'fatal: unexpected positional arguments'
    [[ $OSTYPE == darwin* ]] || abend 'fatal: nudge install requires macOS'
    setopt localoptions pipefail
    typeset label=com.flatheadmill.muster.nudge domain=gui/$EUID
    typeset agents=$HOME/Library/LaunchAgents nudge_home REPLY
    typeset plist=$agents/$label.plist staged
    typeset search=$HOME/.local/bin:$HOME/.asdf/shims:$HOME/.dotfiles/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin
    muster_nudge_home
    ! muster_omp_exists "$nudge_home/errors.log" || muster_omp_file "$nudge_home/errors.log"
    mkdir -p -- "$agents" || return
    staged=$(mktemp "$agents/.$label.XXXXXX") || return
    {
        # Express all sixty minutes explicitly. launchd is a clock, not the
        # cron matcher: its Day and Weekday can only be combined with OR.
        jq -n --arg label "$label" --arg muster "${zshctl[argzero]:A}" \
            --arg search "$search" --arg state "${nudge_home:a:h}" '
            {Label:$label, ProgramArguments:[$muster, "nudge", "tick"],
             EnvironmentVariables:{PATH:$search, MUSTER_STATE_HOME:$state},
             RunAtLoad:true, StartCalendarInterval:[range(60) | {Minute:.}],
             StandardErrorPath:($state + "/nudge/errors.log")}
        ' | plutil -convert xml1 -o "$staged" - || return
        plutil -lint "$staged" >/dev/null || return
        if muster_omp_exists "$plist"; then
            muster_omp_file "$plist"
            cmp -s "$plist" "$staged" ||
                abend 'fatal: refusing to replace a different LaunchAgent: %s' "$plist"
            if launchctl print "$domain/$label" >/dev/null 2>&1; then
                print -r -- "already installed $label"
                return 0
            fi
        else
            ! launchctl print "$domain/$label" >/dev/null 2>&1 ||
                abend 'fatal: service already loaded without %s' "$plist"
            mv -- "$staged" "$plist" || return
            staged=
        fi
        launchctl bootstrap "$domain" "$plist" || return
        print -r -- "installed $label"
    } always {
        [[ -z $staged ]] || rm -f -- "$staged"
    }
}
