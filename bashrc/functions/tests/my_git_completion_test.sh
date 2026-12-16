#!/usr/bin/env bash
set -e

source /usr/share/bash-completion/completions/git
source "$(dirname "${BASH_SOURCE[0]}")/../../bash_completion"

assert_completion() {
    local expected=$1
    local candidate=$2
    shift 2
    COMP_WORDS=("$@")
    COMP_CWORD=$((${#COMP_WORDS[@]} - 1))
    COMP_LINE="${COMP_WORDS[*]}"
    COMP_POINT=${#COMP_LINE}
    COMPREPLY=()
    local spec function_name found=0 reply
    spec=$(complete -p "${COMP_WORDS[0]}")
    function_name=${spec#* -F }
    function_name=${function_name%% *}
    "$function_name"
    for reply in "${COMPREPLY[@]}"; do
        if [[ "${reply% }" == "$candidate" ]]; then
            found=1
        fi
    done
    if [[ "$found" != "$expected" ]]; then
        printf 'Unexpected completion for %s: %s\n' "$COMP_LINE" "${COMPREPLY[*]}" >&2
        exit 1
    fi
}

assert_completion 1 --inline git diff --inl
assert_completion 1 --inline mygit diff --inl
assert_completion 1 --inline git diff --cached --inl
assert_completion 1 --cached git diff --ca
assert_completion 1 --short git status --sh
for subcommand in show log; do
    assert_completion 1 --inline git "$subcommand" --inl
    assert_completion 1 --inline mygit "$subcommand" --inl
    assert_completion 1 --inline git "$subcommand" -p --inl
    assert_completion 1 --stat git "$subcommand" --sta
    assert_completion 0 --inline git "$subcommand" -- --inl
done
assert_completion 1 oneline git show --format=onel
assert_completion 1 short git log --date=sh
assert_completion 0 --inline git difftool --inl
assert_completion 0 --inline git diff -- --inl
assert_completion 1 --delete-merged git branch --delete-m
assert_completion 1 --delete-merged mygit branch --delete-m
assert_completion 1 --dry-run git branch --dry
assert_completion 1 --merged git branch --merg
assert_completion 0 --delete-merged git status --delete-m

repo=$(mktemp -d)
(
    cd "$repo"
    git init -q
    git -c user.name=t -c user.email=t@t -c commit.gpgsign=false commit -q --allow-empty -m init
    git branch topic-branch
    assert_completion 1 topic-branch vgdiff top
    assert_completion 0 topic-branch vgdiff HEAD -- top
    # `show` is a vgdiff subcommand, offered only as the first word.
    assert_completion 1 show vgdiff sh
    assert_completion 1 topic-branch vgdiff ""
    assert_completion 0 show vgdiff HEAD sh
    assert_completion 1 topic-branch vgdiff show top
)
rm -rf "$repo"
[[ "$(complete -p vgdiff)" == *"-o default"* ]] || {
    printf 'vgdiff lacks file completion fallback\n' >&2
    exit 1
}

source "$(dirname "${BASH_SOURCE[0]}")/../../bash_completion"
assert_completion 1 --inline git diff --inl
assert_completion 1 --inline git show --inl
assert_completion 1 --inline git log --inl
# Git completion is lazy-loaded; the mygit block must not depend on it.
bash -c 'source /usr/share/bash-completion/bash_completion
    source "$1"
    complete -p mygit' _ "$(dirname "${BASH_SOURCE[0]}")/../../bash_completion" >/dev/null || {
    printf 'mygit completion is not registered before git completion loads\n' >&2
    exit 1
}
printf 'mygit completion tests passed\n'
