# vgdiff [show] [REV...] [--] [path...]
# Review changes in Vim's read-only :InlineDiffView (~/.vimcnk), one tab per
# file or C/C++ header/source pair. Revisions follow git diff (REV, A B, A..B, A...B, C^!, --cached);
# REV defaults to HEAD and ':0' is the index. `vgdiff show [C]` is C^!
# (`vgdiff -- show` for a file named show). A directory expands to its
# changed files, skipping pure renames, and unchanged files are dropped; with
# nothing left Vim is not started. Without paths, $hcppfiles (set by hcpp) is
# used, else every changed file in the repository.

vgdiff()
{
    local max_files=60 show=0
    local -a revs=() paths=()
    if [[ "${1-}" == show ]]; then
        show=1
        shift
    fi
    __vgdiff_split "$@" || return 1
    if ((show)); then
        if ((${#revs[@]} > 1)) || [[ "${revs[0]-}" == *..* || "${revs[0]-}" == *'^!' || "${revs[0]-}" == -* ]]; then
            printf 'vgdiff: show takes one commit\n' >&2
            return 1
        fi
        revs=("${revs[0]:-HEAD}^!")
    fi
    __vgdiff_check_revs "${revs[@]}" || return 1
    ((${#revs[@]})) || revs=(HEAD)

    local -a files=()
    local name
    while IFS= read -r -d '' name; do
        files+=("$name")
    done < <(__vgdiff_files "${#revs[@]}" "${revs[@]}" "${paths[@]}")
    if ((${#files[@]} == 0)); then
        __vgdiff_no_changes "${#paths[@]}"
        return 1
    fi
    if ((${#files[@]} > max_files)); then
        printf 'vgdiff: too many files (%d > %d); narrow the paths\n' \
            "${#files[@]}" "$max_files" >&2
        return 1
    fi
    command vim -c "$(__vgdiff_vim_cmd "${#revs[@]}" "${revs[@]}" "${files[@]}")"
}

# Report an empty file list. $hcppfiles may be left over from an earlier hcpp,
# so name it rather than suggest the revisions have no changes.
# Arguments: the number of paths given.
__vgdiff_no_changes()
{
    local -a hcpp=()
    if (($1 == 0)) && [[ -n "${hcppfiles-}" ]]; then
        read -ra hcpp <<<"$hcppfiles"
        printf 'vgdiff: no changes in $hcppfiles (%d file%s); pass paths, e.g. -- .\n' \
            "${#hcpp[@]}" "$( ((${#hcpp[@]} == 1)) || printf s)" >&2
    else
        printf 'vgdiff: no changes\n' >&2
    fi
}

# Split arguments into the caller's revs and paths like git: with --, all
# before it are revisions; without, leading arguments while they are ones.
__vgdiff_split()
{
    local arg sep=0
    for arg in "$@"; do
        [[ "$arg" == -- ]] && sep=1
    done
    if ((sep)); then
        while [[ "$1" != -- ]]; do
            if ! __vgdiff_is_rev "$1"; then
                printf 'vgdiff: unknown revision: %s\n' "$1" >&2
                return 1
            fi
            revs+=("$1")
            shift
        done
        shift
    else
        while (($#)) && __vgdiff_is_rev "$1"; do
            if [[ "$1" != -* && -e "$1" ]]; then
                printf 'vgdiff: ambiguous argument %s: use -- to separate paths\n' "$1" >&2
                return 1
            fi
            revs+=("$1")
            shift
        done
    fi
    paths=("$@")
}

# The combinations git diff accepts: a range alone, --cached with at most one
# revision, or up to two revisions (':0' only alone, as the index side).
__vgdiff_check_revs()
{
    local rev cached=0 plain=0 range=0 index=0
    for rev in "$@"; do
        case $rev in
        --cached | --staged) cached=1 ;;
        *..* | *'^!') range=1 ;;
        :0) index=1 plain=$((plain + 1)) ;;
        *) plain=$((plain + 1)) ;;
        esac
    done
    if ((range && $# > 1 || cached && plain > 1 || plain > 2 || index && $# > 1)); then
        printf 'vgdiff: too many revisions\n' >&2
        return 1
    fi
}

# Files to show, NUL-separated: directories expand to their changed files
# and files without changes are dropped.
# Arguments: the number of revs, the revs, then the paths.
__vgdiff_files()
{
    local -a revs=("${@:2:$1}") paths=("${@:$1+2}") against=()
    local rev path dir name worktree=1
    for rev in "${revs[@]}"; do
        # The index is compared by a plain `git diff`.
        [[ "$rev" == :0 ]] || against+=("$rev")
        [[ "$rev" == -* || "$rev" == *..* || "$rev" == *'^!' ]] && worktree=0
    done
    ((${#against[@]} > 1)) && worktree=0
    if ((${#paths[@]} == 0)); then
        if [[ -n "${hcppfiles-}" ]]; then
            read -ra paths <<<"$hcppfiles"
        else
            paths=("$(command git rev-parse --show-toplevel)") || return 1
        fi
    fi
    for path in "${paths[@]}"; do
        if [[ -d "$path" ]]; then
            dir=$(cd "$path" && pwd) || return 1
            while IFS= read -r -d '' name; do
                printf '%s\0' "$dir/$name"
            done < <(__vgdiff_changed "$dir" "${against[@]}")
        elif __vgdiff_has_diff "$path" "$worktree" "${against[@]}"; then
            printf '%s\0' "$path"
        fi
    done
}

# Whether a file differs between the git diff revisions, checked in its own
# repository. Untracked files count when the new side is the work tree, where
# the view shows them as added; git errors keep the file for Vim to report.
# Arguments: the file, whether the new side is the work tree, the revisions.
__vgdiff_has_diff()
{
    local file dir=${1%/*}
    [[ "$1" == */* ]] || dir=.
    while [[ ! -d "$dir" ]]; do
        dir=${dir%/*}
        [[ -n "$dir" ]] || dir=/
    done
    file=$(cd "$dir" && pwd)/${1##*/}
    if (($2)) && [[ -n "$(command git -C "$dir" ls-files --others --exclude-standard \
        -- "$file" 2>/dev/null)" ]]; then
        return 0
    fi
    command git -C "$dir" diff --quiet "${@:3}" -- "$file" 2>/dev/null
    (($? != 0))
}

# :InlineDiffView takes <f-args>: escape backslashes and whitespace.
# Arguments: the number of revs, the revs, then the files.
__vgdiff_vim_cmd()
{
    local -a revs=("${@:2:$1}") files=("${@:$1+2}")
    local cmd=InlineDiffView f
    for f in "${revs[@]}" -- "${files[@]}"; do
        if [[ "$f" != -- ]]; then
            f=${f//\\/\\\\}
            f=${f// /\\ }
            f=${f//$'\t'/\\$'\t'}
        fi
        cmd+=" $f"
    done
    printf '%s' "$cmd"
}

# A revision argument: a commit, ':0', --cached/--staged, or a range form.
__vgdiff_is_rev()
{
    local a b
    case $1 in
    --cached | --staged | :0) return 0 ;;
    -*) return 1 ;;
    *'^!') __vgdiff_is_commit "${1%'^!'}" ;;
    *...*)
        a=${1%%...*} b=${1#*...}
        __vgdiff_is_commit "${a:-HEAD}" && __vgdiff_is_commit "${b:-HEAD}"
        ;;
    *..*)
        a=${1%%..*} b=${1#*..}
        __vgdiff_is_commit "${a:-HEAD}" && __vgdiff_is_commit "${b:-HEAD}"
        ;;
    *) __vgdiff_is_commit "$1" ;;
    esac
}

__vgdiff_is_commit()
{
    command git rev-parse --verify --quiet "$1^{commit}" >/dev/null
}

# Changed files under a directory, relative to it and NUL-separated; renames
# give the new name and pure renames (no content change) are skipped.
# Arguments: the directory, then the git diff revisions.
__vgdiff_changed()
{
    local dir=$1 status name
    shift
    while IFS= read -r -d '' status; do
        IFS= read -r -d '' name
        if [[ "$status" == [RC]* ]]; then
            IFS= read -r -d '' name
            [[ "$status" == R100 ]] && continue
        fi
        printf '%s\0' "$name"
    done < <(command git -C "$dir" diff -z -M --name-status --relative "$@" -- .)
}
