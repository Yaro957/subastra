#!/usr/bin/env bash
# SUBASTRA v2.2 - parallel passive subdomain enumeration
# Tools: Subfinder | Assetfinder | Amass
set -uo pipefail

OUT="$PWD/recon"
WILDCARD_FILE="" ROOT_FILE=""
JOBS=5            # domains scanned at once (subfinder + assetfinder)
AMASS_LIMIT=10    # max minutes per domain for amass
RUN_AMASS=1

usage() {
    cat <<'USAGE'
Usage: subastra [-w wildcard_file] [-r root_file] [-j jobs] [-t minutes] [-f]
  -j N   domains in parallel (default 5)
  -t N   amass time limit per domain, minutes (default 10)
  -f     fast mode: skip amass
USAGE
}

while getopts ":w:r:j:t:fh" opt; do
    case "$opt" in
        w) WILDCARD_FILE="$OPTARG" ;;
        r) ROOT_FILE="$OPTARG" ;;
        j) JOBS="$OPTARG" ;;
        t) AMASS_LIMIT="$OPTARG" ;;
        f) RUN_AMASS=0 ;;
        h) usage; exit 0 ;;
        *) usage; exit 1 ;;
    esac
done

[[ "$JOBS" =~ ^[1-9][0-9]*$ && "$AMASS_LIMIT" =~ ^[1-9][0-9]*$ ]] || { echo "[!] -j and -t need positive numbers"; exit 1; }
[[ -n "$WILDCARD_FILE$ROOT_FILE" ]] || { usage; exit 1; }
for f in "$WILDCARD_FILE" "$ROOT_FILE"; do
    [[ -z "$f" || -f "$f" ]] || { echo "[!] File not found: $f"; exit 1; }
done

for t in subfinder assetfinder amass; do
    command -v "$t" >/dev/null || echo "[!] $t not found - skipping"
done

mkdir -p "$OUT"/{subfinder,assetfinder,amass,combined} "$OUT"/logs/{subfinder,assetfinder,amass}
TARGETS="$OUT/combined/normalized-targets.txt"

# Normalize: strip CR, spaces, comments, "*." and trailing dot; lowercase
for f in "$WILDCARD_FILE" "$ROOT_FILE"; do
    [[ -n "$f" ]] && { cat "$f"; echo; }
done | tr -d '\r \t' | tr 'A-Z' 'a-z' \
     | sed -e '/^#/d' -e 's/^\*\.//' -e 's/\.$//' \
     | grep -E '^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}$' \
     | sort -u > "$TARGETS"

[[ -s "$TARGETS" ]] || { echo "[!] No valid domains found."; exit 1; }
TOTAL=$(wc -l < "$TARGETS")

fast_scan() {
    local d="$1"
    : > "$OUT/subfinder/$d.txt"; : > "$OUT/assetfinder/$d.txt"
    if command -v subfinder >/dev/null; then
        subfinder -d "$d" -silent -o "$OUT/subfinder/$d.txt" \
            >/dev/null 2>"$OUT/logs/subfinder/$d.log" || echo "[!] subfinder failed: $d" &
    fi
    if command -v assetfinder >/dev/null; then
        assetfinder --subs-only "$d" > "$OUT/assetfinder/$d.txt" \
            2>"$OUT/logs/assetfinder/$d.log" || echo "[!] assetfinder failed: $d" &
    fi
    wait
    echo "[+] fast tools done: $d"
}
export -f fast_scan
export OUT

# Amass runs in its own lane, one domain at a time, to avoid
# parallel instances fighting over its local database
amass_lane() {
    local d
    while IFS= read -r d; do
        : > "$OUT/amass/$d.txt"
        timeout "$((AMASS_LIMIT + 1))m" amass enum -passive -d "$d" \
            -timeout "$AMASS_LIMIT" -o "$OUT/amass/$d.txt" \
            </dev/null >/dev/null 2>"$OUT/logs/amass/$d.log" \
            || echo "[!] amass failed or timed out: $d"
        # v5 keeps results in its database, so -o can be empty
        [[ -s "$OUT/amass/$d.txt" ]] ||
            amass subs -names -d "$d" > "$OUT/amass/$d.txt" 2>>"$OUT/logs/amass/$d.log"
        # keep only hostnames (v4 writes relationship lines)
        grep -oiE "([a-z0-9_-]+\.)*${d//./\\.}\b" "$OUT/amass/$d.txt" | sort -u > "$OUT/amass/$d.tmp"
        mv "$OUT/amass/$d.tmp" "$OUT/amass/$d.txt"
        echo "[+] amass done: $d"
    done < "$TARGETS"
}

echo "[*] SUBASTRA v2.2 | targets: $TOTAL | parallel: $JOBS"
SECONDS=0

if (( RUN_AMASS )) && command -v amass >/dev/null; then
    amass_lane &
fi
xargs -P "$JOBS" -I{} bash -c 'fast_scan "$1"' _ {} < "$TARGETS"
wait

# Combine only this run's targets
for tool in subfinder assetfinder amass; do
    while IFS= read -r d; do
        [[ $tool == amass && $RUN_AMASS == 0 ]] && continue
        [[ -f "$OUT/$tool/$d.txt" ]] && { cat "$OUT/$tool/$d.txt"; echo; }
    done < "$TARGETS" | sed '/^[[:space:]]*$/d' > "$OUT/combined/$tool.txt"
    echo "[+] $tool: $(wc -l < "$OUT/combined/$tool.txt")"
done

cat "$OUT"/combined/{subfinder,assetfinder,amass}.txt \
    | tr 'A-Z' 'a-z' | sort -u > "$OUT/combined/subdomains.txt"

echo "[+] Unique: $(wc -l < "$OUT/combined/subdomains.txt") | time: ${SECONDS}s"
echo "[+] Output: $OUT/combined/subdomains.txt"
