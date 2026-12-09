#!/usr/bin/env bash
# organize.sh - Sort ALREADY-normalized videos in NormalizedVideo/ into per-source sub-folders.
# Only moves files that sit directly in NormalizedVideo/ (renames only, content never changed).
# Default is a dry run. Use --apply to really move. Never overwrites (mv -n).
set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=sources.sh
source "$SCRIPT_DIR/sources.sh"
# shellcheck source=media_scan.sh
source "$SCRIPT_DIR/media_scan.sh"

APPLY=0
[[ "${1:-}" == "--apply" ]] && APPLY=1
[[ "${1:-}" == "-h" || "${1:-}" == "--help" ]] && { echo "Usage: q organize [--apply]   (default: dry run)"; exit 0; }

ROOT="$SRC_OUT_ROOT"
[[ -d "$ROOT" ]] || { echo "Not found: $ROOT" >&2; exit 1; }
LOG="$SCRIPT_DIR/media_processor_log.txt"

# Filename keywords that must never be moved (folder-path words like whatsapp/1dmp don't apply here).
NAME_EXCL=()
for w in "${EXCLUDE_WORDS[@]}"; do
    case "$w" in whatsapp|1dmp|normalizedvideo|*/*) continue ;; esac
    NAME_EXCL+=("$w")
done

classify() {   # echoes the source folder for a file name (without extension)
    local n="$1" ln="${1,,}" id
    if   [[ "$n" =~ _[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{15,20}(_[0-9]+|_h264)*$ ]]; then echo TikTok
    elif [[ "$n" =~ _[67][0-9]{18}(_[0-9]+|_h264)*$ ]]; then echo TikTok
    elif [[ "$n" =~ _[0-9]{18,19}(_[0-9]+)*$ ]]; then echo Twitter
    elif [[ "$n" =~ ^(Facebook|Video)_ || "$ln" == *views* || "$ln" == *reactions* ]]; then echo Facebook
    elif [[ "$n" =~ _[0-9]{14,17}(_[0-9]+)*$ ]]; then echo Facebook
    elif [[ "$n" =~ _([A-Za-z0-9_-]{11})(_[0-9]+)?$ ]]; then
        id="${BASH_REMATCH[1]}"
        if [[ "$id" =~ [a-z0-9][A-Z] ]]; then echo YouTube; else echo Other; fi
    else echo Other
    fi
}

declare -A CNT=() SAMPLE=()
moved=0; skipped_excl=0; exists=0; total=0
SCANQ="$(mktemp)"
trap 'rm -f "$SCANQ" "$SCANQ.s" "$SCANQ".chunk.*' EXIT

while IFS= read -r -d '' f; do
    name="$(basename -- "$f")"; stem="${name%.*}"; lname="${stem,,}"
    (( ++total ))
    ex=0
    for w in "${NAME_EXCL[@]}"; do [[ "$lname" == *"$w"* ]] && { ex=1; break; }; done
    if (( ex )); then (( ++skipped_excl )); continue; fi
    cat="$(classify "$stem")"
    CNT[$cat]=$(( ${CNT[$cat]:-0} + 1 ))
    [[ -z "${SAMPLE[$cat]:-}" ]] && SAMPLE[$cat]="${name:0:60}"
    if (( APPLY )); then
        mkdir -p "$ROOT/$cat" || continue
        if [[ -e "$ROOT/$cat/$name" ]]; then (( ++exists )); continue; fi
        if mv -n "$f" "$ROOT/$cat/$name" 2>/dev/null; then
            printf '%s\n%s\n' "$f" "$ROOT/$cat/$name" >> "$SCANQ"; (( ++moved ))
        fi
    fi
done < <(find "$ROOT" -maxdepth 1 -type f \( -iname '*.mp4' -o -iname '*.mkv' -o -iname '*.webm' -o -iname '*.mov' -o -iname '*.avi' -o -iname '*.3gp' -o -iname '*.ts' -o -iname '*.flv' -o -iname '*.m4v' \) ! -name '.*' -print0)

echo "Files directly in NormalizedVideo: $total   (kept untouched because of exclude words: $skipped_excl)"
for c in TikTok Twitter Facebook YouTube Other; do
    [[ -n "${CNT[$c]:-}" ]] && printf '  %-9s %5d   e.g. %s\n' "$c" "${CNT[$c]}" "${SAMPLE[$c]}"
done

if (( APPLY )); then
    if [[ -s "$SCANQ" ]]; then
        # sync MediaStore in chunks so the Gallery shows the new locations
        sort -u "$SCANQ" > "$SCANQ.s"
        split -l 150 "$SCANQ.s" "$SCANQ.chunk."
        for c in "$SCANQ".chunk.*; do [[ -f "$c" ]] && scan_queue "$c"; done
    fi
    printf '[%s] [ORGANIZE] moved=%d exists_skipped=%d excluded=%d\n' "$(date '+%F %T')" "$moved" "$exists" "$skipped_excl" >> "$LOG"
    echo "Moved: $moved   (name already existed in target, left in place: $exists)"
else
    echo "Dry run only - nothing moved. To do it:  q organize --apply"
fi
