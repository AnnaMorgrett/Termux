#!/usr/bin/env bash
# sources.sh - Allowlist of input folders, exclude list, and per-source output names.
# Sourced by normalize.sh and q.sh. Read-only helpers; never touches files.

_SRC_SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC_SD="${MEDIA_DIR:-/storage/emulated/0}"
SRC_DATA="${SRC_DATA_DIR:-$_SRC_SELF/data}"
SRC_CONF="$SRC_DATA/sources.conf"       # extra lines: /full/path|Name
EXC_CONF="$SRC_DATA/exclude.conf"       # extra lines: keyword or folder (case-insensitive)
SRC_YTDLP="$SRC_SD/Download/yt-dlp"
SRC_OUT_ROOT="$SRC_SD/Movies/NormalizedVideo"

# Built-in allowlist. Anything not listed here is never scanned.
SOURCE_MAP=(
    "$SRC_SD/DCIM/TikTok|TikTok"
    "$SRC_YTDLP|yt-dlp"
    "$SRC_SD/Download/Twitter|Twitter"
    "$SRC_SD/Download/X|Twitter"
    "$SRC_SD/DCIM/Twitter|Twitter"
)

# Built-in excludes: matched (case-insensitive) against the FOLDER path only.
EXCLUDE_WORDS=(hentai porn nsfw xxx adult lewd whatsapp 1dmp /android/ normalizedvideo)

src_clean_name() {   # letters/digits/dash/underscore only; never ends in "normalized"
    local n
    n=$(printf '%s' "$1" | LC_ALL=C tr -cs 'A-Za-z0-9_-' '_' | sed 's/^_*//;s/_*$//')
    n=$(printf '%s' "$n" | sed -E 's/[_-]*[Nn]ormali[sz]ed$//')
    [[ -z "$n" ]] && n="Other"
    printf '%s' "${n:0:40}"
}

src_load_user() {    # appends user lines from conf files to SOURCE_MAP / EXCLUDE_WORDS
    local line p n
    if [[ -f "$SRC_CONF" ]]; then
        while IFS= read -r line || [[ -n "$line" ]]; do
            line="${line//$'\r'/}"
            [[ "$line" == /*"|"* ]] || continue
            p="${line%%|*}"; n="$(src_clean_name "${line#*|}")"
            SOURCE_MAP+=("${p%/}|$n")
        done < "$SRC_CONF"
    fi
    if [[ -f "$EXC_CONF" ]]; then
        while IFS= read -r line || [[ -n "$line" ]]; do
            line="${line%%#*}"; line="${line//[$'\r\t']/}"
            line="${line#"${line%%[![:space:]]*}"}"; line="${line%"${line##*[![:space:]]}"}"
            [[ -n "$line" ]] && EXCLUDE_WORDS+=("${line,,}")
        done < "$EXC_CONF"
    fi
}
src_load_user

# Unique list of allowlisted input folders.
src_dirs() {
    local e; declare -A seen=()
    for e in "${SOURCE_MAP[@]}"; do
        [[ -n "${seen[${e%%|*}]:-}" ]] || { seen[${e%%|*}]=1; printf '%s\n' "${e%%|*}"; }
    done
}

# 0 = excluded (do not touch). Checks the folder part of the path only.
src_is_excluded() {
    local dir lp w
    dir="$(dirname -- "$1")/"
    lp="${dir,,}"
    for w in "${EXCLUDE_WORDS[@]}"; do
        [[ "$lp" == *"$w"* ]] && return 0
    done
    return 1
}

# find depth: yt-dlp keeps one sub-folder per site, everything else is flat.
src_depth() { [[ "$1" == "$SRC_YTDLP" ]] && echo 2 || echo 1; }

# Output sub-folder name for a given input file.
src_for_file() {
    local f="$1" e dir name rel
    if [[ "$f" == "$SRC_YTDLP"/*/* ]]; then
        rel="${f#"$SRC_YTDLP"/}"; rel="${rel%%/*}"
        case "${rel,,}" in
            youtube|youtubetab|youtubeshorts) name="YouTube" ;;
            tiktok|tiktokvm|tiktokuser)       name="TikTok" ;;
            twitter|twitterbroadcast|x)       name="Twitter" ;;
            facebook|facebookreel)            name="Facebook" ;;
            instagram|instagramstory)         name="Instagram" ;;
            generic)                          name="Other" ;;
            *)                                name="$(src_clean_name "$rel")" ;;
        esac
        printf '%s' "$name"; return
    fi
    for e in "${SOURCE_MAP[@]}"; do
        dir="${e%%|*}"; name="${e#*|}"
        [[ "$name" == "yt-dlp" ]] && continue
        [[ "$f" == "$dir"/* ]] && { printf '%s' "$name"; return; }
    done
    printf 'Other'
}
