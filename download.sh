#!/usr/bin/env bash
# download.sh - Termux yt-dlp downloader (TikTok, Facebook, YouTube, etc.) without root.
set -euo pipefail

if [[ -t 1 ]]; then
    C_BLUE='\033[0;34m' C_GREEN='\033[0;32m' C_YELLOW='\033[0;33m' C_RED='\033[0;31m' C_RESET='\033[0m'
else
    C_BLUE='' C_GREEN='' C_YELLOW='' C_RED='' C_RESET=''
fi

readonly SD="${MEDIA_DIR:-/storage/emulated/0}"
readonly DL_DIR="$SD/Download/yt-dlp"
readonly FB_COOKIES="${FB_COOKIES:-$HOME/fb_cookies.txt}"

fb_root_fetch() {
    command -v su >/dev/null 2>&1 || return 1
    local tmp uid gid
    uid=$(id -u); gid=$(id -g)
    tmp=$(mktemp -d "$HOME/.fbck.XXXXXX") || return 1
    timeout 25 su -M -c "
        db=\$(ls -t /data/data/*/files/mozilla/*/cookies.sqlite 2>/dev/null | head -1)
        [ -n \"\$db\" ] || exit 3
        cp \"\$db\" '$tmp'/cookies.sqlite
        [ -f \"\$db-wal\" ] && cp \"\$db-wal\" '$tmp'/cookies.sqlite-wal
        chown -R $uid:$gid '$tmp'
    " >/dev/null 2>&1 || { rm -rf "$tmp"; return 1; }
    python3 - "$tmp/cookies.sqlite" "$FB_COOKIES" <<'PY' || { rm -rf "$tmp"; return 1; }
import os, sqlite3, sys
db, out = sys.argv[1], sys.argv[2]
c = sqlite3.connect(db)
try:
    rows = c.execute(
        "select host,path,isSecure,expiry,name,value from moz_cookies "
        "where host like '%facebook.com' or host like '%fb.com'"
    ).fetchall()
finally:
    c.close()
if not any(r[4] == "c_user" for r in rows):
    sys.exit(1)
lines = ["# Netscape HTTP Cookie File"]
for host, path, sec, exp, name, val in rows:
    exp = int(exp or 0)
    if exp > 10**11:
        exp //= 1000
    lines.append("\t".join([
        host, "TRUE" if host.startswith(".") else "FALSE", path,
        "TRUE" if sec else "FALSE", str(exp), name, val
    ]))
tmpf = f"{out}.tmp.{os.getpid()}"
with open(tmpf, "w") as f:
    f.write("\n".join(lines) + "\n")
os.chmod(tmpf, 0o600)
os.replace(tmpf, out)
PY
    rm -rf "$tmp"
    printf "${C_GREEN}[✓] Facebook cookies fetched from browser (root)${C_RESET}\n"
}

fb_import_cookies() {
    local f newest="" best=0 m tmpc
    for f in "$SD"/Download/*cookies*.txt "$SD"/Download/*facebook*.txt "$SD"/Download/*.cookies; do
        [[ -f "$f" ]] || continue
        grep -q -E "(^|[[:space:]])c_user([[:space:]]|$)" "$f" 2>/dev/null || continue
        m=$(stat -c %Y "$f" 2>/dev/null || echo 0)
        (( m >= best )) && { best=$m; newest="$f"; }
    done
    if [[ -n "$newest" ]]; then
        tmpc="${FB_COOKIES}.tmp.$$"
        if cp -f "$newest" "$tmpc" && chmod 600 "$tmpc" && mv -f "$tmpc" "$FB_COOKIES"; then
            rm -f "$newest"
            printf "${C_GREEN}[✓] Imported Facebook cookies from %s${C_RESET}\n" "$newest"
        else
            rm -f "$tmpc"
        fi
    fi
    if [[ ! -s "$FB_COOKIES" ]]; then
        printf "${C_YELLOW}[!] No Facebook cookies. Export them from Fennec to Download/ and rerun.${C_RESET}\n" >&2
    elif ! grep -q -E "(^|[[:space:]])c_user([[:space:]]|$)" "$FB_COOKIES"; then
        printf "${C_YELLOW}[!] %s has no c_user (expired). Re-export.${C_RESET}\n" "$FB_COOKIES" >&2
    fi
}

show_help() {
    cat << EOF
Usage: dl <URL> [yt-dlp options...]

Downloads media via yt-dlp into:
  $DL_DIR
EOF
}

[[ "${1:-}" == "-h" || "${1:-}" == "--help" ]] && { show_help; exit 0; }
if [[ $# -lt 1 ]]; then
    printf "${C_RED}[ERROR] Missing URL argument.${C_RESET}\n" >&2
    show_help >&2
    exit 2
fi

mkdir -p "$DL_DIR"
url="$1"
shift

site_args=()
case "${url,,}" in
    *facebook.com*|*fb.watch*|*fb.com*)
        if [[ ! -s "$FB_COOKIES" ]] || ! grep -q -E "(^|[[:space:]])c_user([[:space:]]|$)" "$FB_COOKIES" \
           || [[ -n "$(find "$FB_COOKIES" -mmin +360 2>/dev/null)" ]]; then
            fb_root_fetch || true
        fi
        fb_import_cookies
        [[ -s "$FB_COOKIES" ]] && site_args+=(--cookies "$FB_COOKIES")
        if python3 -c 'import curl_cffi' 2>/dev/null; then
            site_args+=(--impersonate firefox)
        else
            printf "${C_YELLOW}[~] Tip: install curl_cffi for better Facebook support (pip install curl_cffi).${C_RESET}\n"
        fi
        ;;
    *tiktok.com*)
        site_args+=(--extractor-args "tiktok:api_hostname=api22-normal-c-useast2a.tiktokv.com")
        ;;
esac

result_args=()
[[ -n "${DL_RESULT_FILE:-}" ]] && result_args=(--print-to-file "after_move:filepath" "$DL_RESULT_FILE")

printf "${C_BLUE}[*] Downloading:${C_RESET} %s\n" "$url"

YT_PID=""
trap '[[ -n "$YT_PID" ]] && { kill "$YT_PID" 2>/dev/null; wait "$YT_PID" 2>/dev/null; }; exit 143' INT TERM HUP

run_ytdlp() {
    local rc=0
    yt-dlp \
        --no-mtime \
        -S "vcodec:h264,res,acodec:m4a" \
        --merge-output-format mp4 \
        -P "$DL_DIR" \
        -o "%(extractor_key)s/%(title).100B [%(id)s].%(ext)s" \
        "${result_args[@]}" \
        "${site_args[@]}" \
        "$@" \
        "$url" &
    YT_PID=$!
    wait "$YT_PID" || rc=$?
    YT_PID=""
    return "$rc"
}

max_tries=1
[[ "${url,,}" == *tiktok.com* ]] && max_tries=6
try=1
while :; do
    rc=0
    run_ytdlp "$@" || rc=$?
    (( rc == 0 )) && break
    if (( try >= max_tries )); then
        printf "${C_RED}[x] Download failed (exit %s).${C_RESET}\n" "$rc" >&2
        exit "$rc"
    fi
    (( ++try ))
    printf "${C_YELLOW}[~] Retry %s/%s in 6s...${C_RESET}\n" "$try" "$max_tries"
    sleep 6
done

printf "${C_GREEN}[✓] Download complete.${C_RESET}\n"
