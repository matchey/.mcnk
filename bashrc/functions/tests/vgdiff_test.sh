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

# Given files without changes are dropped; untracked ones count as added.
assert_error 'no changes' clean/x.txt
assert_vim "$(cmd HEAD -- a.txt)" a.txt clean/x.txt
echo u >u.txt
assert_vim "$(cmd HEAD -- u.txt)" u.txt
assert_error 'no changes' feat..HEAD -- u.txt
rm u.txt
hcppfiles="$repo/clean/x.txt $repo/a.txt"
assert_vim "$(cmd HEAD -- "$repo/a.txt")"
# The message names $hcppfiles, which may be left over from an earlier hcpp.
hcppfiles="$repo/clean/x.txt"
assert_error 'no changes in $hcppfiles (1 file); pass paths' HEAD
hcppfiles="$repo/clean/x.txt $repo/clean/x.txt"
assert_error 'no changes in $hcppfiles (2 files)' HEAD
# Files of another repository are checked there.
other=$(mktemp -d)
trap 'rm -rf "$repo" "$other"' EXIT
git -C "$other" init -q
printf 'o\n' >"$other/kept.txt"
printf 'o\n' >"$other/same.txt"
git -C "$other" add .
git -C "$other" -c user.name=t -c user.email=t@t -c commit.gpgsign=false commit -q -m o
printf 'n\n' >"$other/kept.txt"
hcppfiles="$other/same.txt $other/kept.txt"
assert_vim "$(cmd HEAD -- "$other/kept.txt")"
hcppfiles=
for f in many/*.txt; do
    echo new >"$f"
done
assert_error 'too many files (61' many
assert_error 'too many revisions' HEAD feat HEAD -- a.txt
assert_error 'too many revisions' feat..HEAD feat -- a.txt
assert_error 'too many revisions' --cached feat HEAD -- a.txt
assert_error 'unknown revision' feat..nosuch -- a.txt
assert_error 'unknown revision' nosuch -- a.txt
echo old >feat
assert_error 'ambiguous' feat
assert_vim "$(cmd HEAD -- feat)" -- feat

rm feat

# Revision ranges as in git diff; the arguments reach Vim unchanged.
git add -A
git commit -q -m second
assert_vim "$(cmd feat HEAD -- a.txt)" feat HEAD a.txt
assert_vim "$(cmd feat..HEAD -- "$repo/d/b.txt" "$repo/d/e/c.txt")" feat..HEAD d
assert_vim "$(cmd feat... -- "$repo/d/b.txt" "$repo/d/e/c.txt")" feat... -- d
assert_vim "$(cmd 'HEAD^!' -- "$repo/d/b.txt" "$repo/d/e/c.txt")" 'HEAD^!' d
assert_error 'no changes' feat..feat -- d
echo staged >a.txt
git add a.txt
assert_vim "$(cmd --cached -- "$repo/a.txt")" --cached
assert_vim "$(cmd --staged feat -- "$repo/a.txt" "$repo/d/b.txt" "$repo/d/e/c.txt" \
    many/1.txt)" --staged feat -- "$repo/a.txt" d many/1.txt
git commit -q -m third

# vgdiff show [C] is C^!.
assert_vim "$(cmd 'HEAD^!' -- "$repo/a.txt")" show
assert_vim "$(cmd 'HEAD~^!' -- "$repo/d/b.txt" "$repo/d/e/c.txt")" show HEAD~ d
assert_error 'no changes' show -- many/1.txt
assert_error 'show takes one commit' show feat HEAD
assert_error 'show takes one commit' show feat..HEAD

# Renames are listed by their new name; pure renames have no diff.
mkdir r
printf '%s\n' 1 2 3 4 5 >r/m.txt
cp r/m.txt r/p.txt
git add r
git commit -q -m r
git mv r/m.txt r/m2.txt
git mv r/p.txt r/p2.txt
printf '%s\n' 1 2 3 4 X >r/m2.txt
git commit -q -am mv
assert_vim "$(cmd 'HEAD^!' -- "$repo/r/m2.txt")" show r

printf 'vgdiff tests passed\n'
