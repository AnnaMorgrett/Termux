#!/usr/bin/env bash
# media_scan.sh - MediaStore scanner via termux-media-scan. Fails loudly.

scan_paths() {
    local -a files=()
    local f
    for f in "$@"; do [[ -n "$f" && -e "$f" ]] && files+=("$f"); done
    (( ${#files[@]} > 0 )) || return 0

    if command -v termux-media-scan >/dev/null 2>&1; then
        if timeout 30 termux-media-scan "${files[@]}" </dev/null >/dev/null 2>&1; then
            return 0
        fi
        printf "[!] termux-media-scan failed or timed out (is Termux:API hidden by HMA?)\n" >&2
    else
        printf "[!] termux-media-scan not found. Run: pkg install termux-api\n" >&2
    fi
    if timeout 10 /system/bin/am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE \
        -d "file://${files[0]}" </dev/null >/dev/null 2>&1; then
        printf "[!] Fallback broadcast sent (may be ignored by Android).\n" >&2
    fi
    return 1
}

scan_queue() {
    local qf="$1" f
    local -a files=()
    [[ -f "$qf" ]] || return 0

    while IFS= read -r f; do
        [[ -n "$f" && -e "$f" ]] && files+=("$f")
    done < <(sort -u "$qf")

    if (( ${#files[@]} == 0 )); then
        : > "$qf" || return 1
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
