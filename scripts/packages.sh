#!/usr/bin/env bash

# Output one unqualified package name per line, in input order, without duplicates.
parse_extra_packages() {
    local input=$1 token
    local -a tokens=()
    local -A seen=()
    input=${input//,/ }
    input=${input//$'\n'/ }
    input=${input//$'\r'/ }
    input=${input//$'\t'/ }
    IFS=' ' read -r -a tokens <<< "$input"
    for token in "${tokens[@]}"; do
        if [[ ! $token =~ ^[a-z0-9][a-z0-9@._+-]*$ ]]; then
            printf 'Invalid extra package name: %q\n' "$token" >&2
            return 1
        fi
        if [[ ! -v 'seen[$token]' ]]; then
            seen[$token]=1
            printf '%s\n' "$token"
        fi
    done
}

# Read a pacman -Sl catalog on stdin. Reject groups and virtual package names.
check_extra_packages() {
    local repo name rest
    local -A available=()
    while read -r repo name rest; do
        case $repo in
            core|extra) available[$name]=1 ;;
        esac
    done
    for name; do
        if [[ ! -v 'available[$name]' ]]; then
            printf 'Extra package not found in core or extra: %s\n' "$name" >&2
            return 1
        fi
    done
}
