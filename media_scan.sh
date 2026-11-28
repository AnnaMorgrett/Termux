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
    [[ -s "$qf" ]] || return 0
    while IFS= read -r f; do
        [[ -n "$f" && -e "$f" ]] && files+=("$f")
    done < <(sort -u "$qf")
    (( ${#files[@]} > 0 )) || return 0
    if scan_paths "${files[@]}"; then
        printf "${C_GREEN:-}[✓] MediaStore synced:${C_RESET:-} %d path(s)\n" "${#files[@]}"
    else
        printf "${C_RED:-}[X] MediaStore scan FAILED:${C_RESET:-} %d path(s) not synced\n" "${#files[@]}" >&2
    fi
}
