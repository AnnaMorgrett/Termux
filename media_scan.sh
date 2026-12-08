#!/usr/bin/env bash
# media_scan.sh - MediaStore scanner via termux-media-scan (indexes new files & reconciles deleted ones).

scan_paths() {
    local sd="${MEDIA_DIR:-/storage/emulated/0}"
    local -a targets=() chunk=()
    local -A seen=()
    local f d i=0 n

    for f in "$@"; do
        [[ -n "$f" ]] || continue
        if [[ -e "$f" ]]; then
            if [[ -z "${seen[$f]:-}" ]]; then
                seen["$f"]=1
                targets+=("$f")
            fi
        else
            # Android ModernMediaScanner ignores non-existent file paths; scanning the
            # existing parent directory reconciles the folder and removes deleted rows.
            d="$(dirname -- "$f")"
            while [[ ! -e "$d" && "$d" == "$sd"/* ]]; do
                d="$(dirname -- "$d")"
            done
            if [[ -d "$d" && "$d" != "$sd" && -z "${seen[$d]:-}" ]]; then
                seen["$d"]=1
                targets+=("$d")
            fi
        fi
    done

    n=${#targets[@]}
    (( n > 0 )) || return 0

    if command -v termux-media-scan >/dev/null 2>&1; then
        while (( i < n )); do
            chunk=("${targets[@]:i:100}")
            if ! timeout 30 termux-media-scan "${chunk[@]}" </dev/null >/dev/null 2>&1; then
                printf "[!] termux-media-scan failed or timed out (is Termux:API hidden by HMA?)\n" >&2
                if timeout 10 /system/bin/am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE \
                    -d "file://${chunk[0]}" </dev/null >/dev/null 2>&1; then
                    printf "[!] Fallback broadcast sent (may be ignored by Android).\n" >&2
                fi
                return 1
            fi
            (( i += 100 ))
        done
        return 0
    else
        printf "[!] termux-media-scan not found. Run: pkg install termux-api\n" >&2
    fi
    if timeout 10 /system/bin/am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE \
        -d "file://${targets[0]}" </dev/null >/dev/null 2>&1; then
        printf "[!] Fallback broadcast sent (may be ignored by Android).\n" >&2
    fi
    return 1
}

scan_queue() {
    local qf="$1" f
    local -a files=()
    [[ -f "$qf" ]] || return 0

    while IFS= read -r f; do
        [[ -n "$f" ]] && files+=("$f")
    done < <(sort -u "$qf" 2>/dev/null)

    if (( ${#files[@]} == 0 )); then
        : > "$qf" || return 1
        printf "[✓] MediaStore up to date (0 pending paths)\n"
        return 0
    fi

    if scan_paths "${files[@]}"; then
        : > "$qf" || {
            printf "[X] Could not clear successful scan queue: %s\n" "$qf" >&2
            return 1
        }
        printf "[✓] MediaStore synced: %d path(s)\n" "${#files[@]}"
    else
        printf "[X] MediaStore scan FAILED: %d path(s) retained for retry\n" "${#files[@]}" >&2
        return 1
    fi
}

# Reconciles input and output media folders with Android's MediaStore so deleted
# source files no longer appear as broken thumbnails in Gallery / WhatsApp.
prune_stale_mediastore() {
    local sd="${MEDIA_DIR:-/storage/emulated/0}" d
    local -a dirs=()
    if declare -F src_dirs >/dev/null 2>&1; then
        while IFS= read -r d; do
            [[ -d "$d" ]] && dirs+=("$d")
        done < <(src_dirs)
    else
        for d in "$sd/DCIM/TikTok" "$sd/Download/yt-dlp" "$sd/Download/Twitter" "$sd/Download/X" "$sd/DCIM/Twitter"; do
            [[ -d "$d" ]] && dirs+=("$d")
        done
    fi
    [[ -d "${SRC_OUT_ROOT:-$sd/Movies/NormalizedVideo}" ]] && dirs+=("${SRC_OUT_ROOT:-$sd/Movies/NormalizedVideo}")
    (( ${#dirs[@]} > 0 )) || return 0

    if scan_paths "${dirs[@]}"; then
        printf "[✓] MediaStore folders reconciled: %d folder(s)\n" "${#dirs[@]}"
    fi
}
