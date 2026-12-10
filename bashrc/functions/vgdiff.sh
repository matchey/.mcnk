# vgdiff [REV] [--] [path...]
# Review changes in Vim's read-only :InlineDiffView (~/.vimcnk), one tab per
# file or C/C++ header/source pair. Arguments follow git diff; REV defaults
# to HEAD and ':0' is the index. A directory expands to its changed files.
# Without paths, $hcppfiles (set by hcpp) is used, else every changed file in
# the repository.

vgdiff()
{
    local max_files=60
    local -a revs=() paths=()
    local arg sep=0
    for arg in "$@"; do
        [[ "$arg" == -- ]] && sep=1
    done
    if ((sep)); then
        while [[ "$1" != -- ]]; do
            revs+=("$1")
            shift
        done
        shift
        paths=("$@")
    elif (($#)) && __vgdiff_is_rev "$1"; then
        if [[ -e "$1" ]]; then
            printf 'vgdiff: ambiguous argument %s: use -- to separate paths\n' "$1" >&2
            return 1
        fi
        revs=("$1")
        shift
        paths=("$@")
    else
        paths=("$@")
    fi
    if ((${#revs[@]} > 1)); then
        printf 'vgdiff: only one revision is allowed\n' >&2
        return 1
    fi
    local rev=${revs[0]:-HEAD}
    if ! __vgdiff_is_rev "$rev"; then
        printf 'vgdiff: unknown revision: %s\n' "$rev" >&2
        return 1
    fi

    local -a files=()
    local name
    while IFS= read -r -d '' name; do
        files+=("$name")
    done < <(__vgdiff_files "$rev" "${paths[@]}")
    if ((${#files[@]} == 0)); then
        printf 'vgdiff: no changes\n' >&2
        return 1
    fi
    if ((${#files[@]} > max_files)); then
        printf 'vgdiff: too many files (%d > %d); narrow the paths\n' \
            "${#files[@]}" "$max_files" >&2
        return 1
    fi
    command vim -c "$(__vgdiff_vim_cmd "$rev" "${files[@]}")"
}

# Files to show, NUL-separated: directories expand to their changed files.
__vgdiff_files()
{
    local rev=$1 path dir name
    shift
    local -a paths=("$@")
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
            done < <(__vgdiff_changed "$dir" "$rev")
        else
            printf '%s\0' "$path"
        fi
    done
}

# :InlineDiffView takes <f-args>: escape backslashes and whitespace.
__vgdiff_vim_cmd()
{
    local cmd="InlineDiffView $1 --" f
    shift
    for f in "$@"; do
        f=${f//\\/\\\\}
        f=${f// /\\ }
        cmd+=" ${f//$'\t'/\\$'\t'}"
    done
    printf '%s' "$cmd"
}

__vgdiff_is_rev()
{
    [[ "$1" == :0 ]] || command git rev-parse --verify --quiet "$1^{commit}" >/dev/null
}

# Changed files under a directory, relative to it and NUL-separated.
__vgdiff_changed()
{
    local -a against=("$2")
    # The index is compared by a plain `git diff`.
    [[ "$2" == :0 ]] && against=()
    command git -C "$1" diff -z --name-only --relative "${against[@]}" -- .
}
