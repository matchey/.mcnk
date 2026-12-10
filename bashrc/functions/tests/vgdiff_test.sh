#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/../vgdiff.sh"

# Capture the Vim launch; Git runs for real in a temporary repository.
command() {
    if [[ "$1" == vim ]]; then
        shift
        printf '<%s>' "$@"
    else
        builtin command "$@"
    fi
}

repo=$(mktemp -d)
trap 'rm -rf "$repo"' EXIT
cd "$repo"
git init -q
git config user.name test
git config user.email test@example.com
git config commit.gpgsign false
mkdir -p d/e clean many
for f in a.txt d/b.txt d/e/c.txt 'sp ace.txt' clean/x.txt; do
    echo old >"$f"
done
for i in $(seq 61); do
    echo old >"many/$i.txt"
done
git add .
git commit -q -m first
git branch feat
for f in a.txt d/b.txt d/e/c.txt 'sp ace.txt'; do
    echo new >"$f"
done

fail() {
    printf '%s\n' "$*" >&2
    exit 1
}

assert_vim() {
    local expected=$1
    shift
    local actual
    actual=$(vgdiff "$@") || fail "vgdiff $* failed"
    [[ "$actual" == "$expected" ]] || fail "vgdiff $*: expected $expected, got $actual"
}

assert_error() {
    local pattern=$1
    shift
    local out err
    if out=$(vgdiff "$@" 2>/tmp/vgdiff_err.$$); then
        fail "vgdiff $*: expected failure, got $out"
    fi
    err=$(</tmp/vgdiff_err.$$)
    rm -f /tmp/vgdiff_err.$$
    [[ -z "$out" ]] || fail "vgdiff $*: launched Vim: $out"
    [[ "$err" == *"$pattern"* ]] || fail "vgdiff $*: expected '$pattern' in: $err"
}

cmd() {
    printf '<-c><InlineDiffView %s>' "$*"
}

# Files and revisions as in git diff.
assert_vim "$(cmd HEAD -- a.txt)" a.txt
assert_vim "$(cmd feat -- a.txt)" feat a.txt
assert_vim "$(cmd feat -- a.txt)" feat -- a.txt
assert_vim "$(cmd HEAD -- 'sp\ ace.txt')" 'sp ace.txt'

# A directory expands to its changed files.
assert_vim "$(cmd HEAD -- "$repo/d/b.txt" "$repo/d/e/c.txt")" d
(cd d && assert_vim "$(cmd HEAD -- "$repo/d/e/c.txt")" e)
git add d/b.txt
assert_vim "$(cmd :0 -- "$repo/d/e/c.txt")" :0 d
git reset -q d/b.txt

# Without paths: $hcppfiles, then every changed file in the repository.
hcppfiles="$repo/a.txt $repo/d/b.txt"
assert_vim "$(cmd HEAD -- "$repo/a.txt" "$repo/d/b.txt")"
hcppfiles=
(cd d && assert_vim "$(cmd feat -- "$repo/a.txt" "$repo/d/b.txt" "$repo/d/e/c.txt" \
    "$repo/sp\ ace.txt")" feat --)

assert_error 'no changes' clean
for f in many/*.txt; do
    echo new >"$f"
done
assert_error 'too many files (61' many
assert_error 'only one revision' HEAD feat -- a.txt
assert_error 'unknown revision' nosuch -- a.txt
echo old >feat
assert_error 'ambiguous' feat
assert_vim "$(cmd HEAD -- feat)" -- feat

printf 'vgdiff tests passed\n'
