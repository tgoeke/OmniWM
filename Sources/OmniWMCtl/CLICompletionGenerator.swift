// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

enum CLICompletionGenerator {
    static func script(for shell: CLIShell) -> String {
        switch shell {
        case .bash:
            #"complete -C 'osctl __complete bash' osctl"#
        case .zsh:
            #"""
            #compdef osctl
            _osctl() { local -a matches; matches=(${(f)"$(osctl __complete zsh "$CURRENT" "${words[@]}")"}); (( $#matches )) && compadd -- $matches }
            if [[ $funcstack[1] == _osctl ]]; then _osctl "$@"; else compdef _osctl osctl; fi
            """#
        case .fish:
            #"complete -c osctl -f -a '(osctl __complete fish -- (commandline -xpc) "$(commandline -ct)")'"#
        case .nu:
            """
            def "nu-complete osctl" [place: record] { ^osctl __complete nu ...$place.command | lines }
            @complete "nu-complete osctl"
            export extern osctl [...args: string]
            """
        }
    }
}
