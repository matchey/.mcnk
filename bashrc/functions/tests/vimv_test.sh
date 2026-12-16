#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/../vim_in_vimterm.sh"

# Capture the Vim launch.
command() {
    if [[ "$1" == vim || "$1" == view ]]; then
        printf '<%s>' "$@"
    else
        builtin command "$@"
    fi
}

fail() {
    printf '%s\n' "$*" >&2
    exit 1
}

expect() {
    local want=$1
    shift
    local got
    got=$(vimv "$@")
    [[ "$got" == "$want" ]] || fail "vimv $*: want $want, got $got"
}

expect '<vim>'
expect '<vim><a.txt>' a.txt
# Grouping into tabs is left to :TabPairs; arguments pass through unchanged.
expect '<vim><a b.txt><m.cpp><inc/m.h><-c><TabPairs>' 'a b.txt' m.cpp inc/m.h
expect '<view><a.txt><b.txt><-c><TabPairs>' -R a.txt b.txt
echo ok
