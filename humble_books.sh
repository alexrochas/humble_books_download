#!/usr/bin/env bash
set -euo pipefail

# Batch download PDFs/EPUBs/CBZs from a Humble Bundle ORDER_ID.
# Requirements: bash, curl, jq, wget
#
# Usage:
#   humble_books.sh -o ORDER_ID -c "session=YOUR_SESSION_COOKIE" [-f "pdf,epub,cbz"] [-d downloads] [-p 4] [--dry-run]
#
# Example:
#   humble_books.sh -o abcd1234efgh5678 -c "session=abc...xyz" -f "pdf,epub,cbz" -d ~/Humble/GoBundle -p 6

help() {
  sed -n '1,200p' "$0" | sed -n '/^# Usage:/,$p' | sed 's/^# \{0,1\}//'
}

ORDER_ID=""
COOKIE=""
FORMATS="PDF,EPUB,CBZ"
OUTDIR="downloads"
PARALLEL=4
DRYRUN=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    -o|--order) ORDER_ID="${2:-}"; shift 2 ;;
    -c|--cookie) COOKIE="${2:-}"; shift 2 ;;
    -f|--formats) FORMATS="${2:-}"; shift 2 ;;
    -d|--dir) OUTDIR="${2:-}"; shift 2 ;;
    -p|--parallel) PARALLEL="${2:-}"; shift 2 ;;
    --dry-run) DRYRUN=1; shift ;;
    -h|--help) help; exit 0 ;;
    *) echo "Unknown arg: $1"; help; exit 1 ;;
  esac
done

if [[ -z "$ORDER_ID" || -z "$COOKIE" ]]; then
  echo "ERROR: -o ORDER_ID and -c COOKIE are required."
  help
  exit 1
fi

# Check deps
for cmd in curl jq wget; do
  command -v "$cmd" >/dev/null 2>&1 || { echo "Missing dependency: $cmd"; exit 1; }
done

mkdir -p "$OUTDIR"

echo "→ Fetching order metadata…"
ORDER_JSON="$OUTDIR/order_${ORDER_ID}.json"
curl -sS \
  -H "Cookie: ${COOKIE}" \
  "https://www.humblebundle.com/api/v1/order/${ORDER_ID}" \
  -o "$ORDER_JSON"

# Validate: does it look like an order JSON?
if ! jq -e '.product | .human_name? // empty' "$ORDER_JSON" >/dev/null; then
  echo "ERROR: Could not read order. Check your ORDER_ID and COOKIE."
  exit 1
fi

echo "→ Order: $(jq -r '.product.human_name // "Unknown"' "$ORDER_JSON")"
echo "→ Filtering formats: ${FORMATS}"

# Build a regex from the comma list, case-insensitive match on file_type
REGEX="^($(echo "$FORMATS" | tr '[:upper:], ' '[:lower:]|'))$"

# Extract direct web URLs, with a best-effort file name (some readers rely on Content-Disposition)
# We keep only items that are downloadable and match the desired file_type.
# Many items expose: .downloads[].download_struct[] = { name, file_type, url: { web, bittorrent } }
# Build URLs; use subproduct.human_name as title; skip small variants
# Build a JSON array from -f "pdf,epub,cbz" (case-insensitive, trims spaces)
FORMATS_JSON=$(printf '%s' "$FORMATS" \
  | tr '[:upper:]' '[:lower:]' \
  | tr ',' '\n' \
  | sed -e 's/^ *//;s/ *$//' \
  | awk 'NF' \
  | jq -Rcs 'split("\n")|map(select(length>0))')

# Keep: title from subproduct, variant name, fallback format = file_type OR name
jq -r --argjson formats "$FORMATS_JSON" '
  .subproducts[] as $s
  | $s.human_name as $title
  | $s.downloads[]
  | .download_struct[]
  | . as $d
  | ($d.file_type // $d.name // "") as $fmt
  | ($fmt | ascii_downcase) as $fmt_lc
  | select( ($formats | index($fmt_lc)) != null )
  | select(.url.web? != null)
  # uncomment the next line to skip smaller variants, if present
  # | select((.small // 0) | tonumber == 0)
  | { title: $title, variant: ($d.name // ""), file_type: $fmt_lc, url: .url.web }
' "$ORDER_JSON" > "$OUTDIR/urls.jsonl"

COUNT=$(wc -l < "$OUTDIR/urls.jsonl" | tr -d ' ')
if [[ "$COUNT" -eq 0 ]]; then
  echo "No matching files found for formats: $FORMATS"
  exit 0
fi

echo "→ Found $COUNT files to download."

download_one() {
  local json="$1"
  [[ -z "$json" ]] && { echo "WARN: empty JSON line, skipping"; return 0; }

  local title variant ftype url
  title=$(jq -r '.title // ""' <<< "$json")
  variant=$(jq -r '.variant // ""' <<< "$json")
  ftype=$(jq -r '.file_type // ""' <<< "$json")
  url=$(jq -r '.url // ""' <<< "$json")
  [[ -z "$url" || "$url" == "null" ]] && { echo "WARN: no web URL for: ${title:-<no-title>}, skipping"; return 0; }

  # lowercased helpers (portable)
  local variant_lc ftype_lc
  variant_lc=$(printf '%s' "$variant" | tr '[:upper:]' '[:lower:]')
  ftype_lc=$(printf '%s' "$ftype"   | tr '[:upper:]' '[:lower:]')

  # Clean base from subproduct title
  local base="${title//\//-}"
  base=$(printf '%s' "$base" | tr -s '[:space:]' ' ' | awk '{$1=$1; print}')
  base=$(printf '%s' "$base" | tr -cd '[:alnum:][:space:]_.(),-')
  [[ -z "$base" ]] && base="file"

  # Append variant only if meaningful
  case "$variant_lc" in
    ""|"pdf"|"cbz"|"epub") ;;      # skip generic labels
    *) base="$base - $variant" ;;
  esac

  # Extension from URL path; fallback to file_type
  local url_path fname ext
  url_path="${url%%\?*}"
  fname="$(basename "$url_path")"
  ext="${fname##*.}"
  if [[ "$ext" == "$fname" || ${#ext} -gt 5 ]]; then
    ext="${ftype_lc:-pdf}"
  else
    ext=$(printf '%s' "$ext" | tr '[:upper:]' '[:lower:]')
  fi

  # Avoid collisions
  local dest="${OUTDIR}/${base}.${ext}"
  if [[ -e "$dest" ]]; then
    local i=1
    while [[ -e "${OUTDIR}/${base} (${i}).${ext}" ]]; do ((i++)); done
    dest="${OUTDIR}/${base} (${i}).${ext}"
  fi

  if [[ "$DRYRUN" -eq 1 ]]; then
    echo "[DRY-RUN] $(basename "$dest")  <--  $url"
    return 0
  fi

  echo "↓ $(basename "$dest")"
  wget --quiet \
    --directory-prefix="$OUTDIR" \
    --timeout=30 --tries=10 --retry-connrefused --waitretry=5 --continue \
    --header="Referer: https://www.humblebundle.com/downloads?key=${ORDER_ID}" \
    -O "$dest" "$url" || {
      echo "WARN: failed to download: $(basename "$dest")"
      return 1
    }
}

export -f download_one
export OUTDIR DRYRUN

# Emit JSON lines as NUL-delimited to avoid word-splitting
emit_nul() {
  # Read stdin line by line and print with \0
  while IFS= read -r line; do
    printf '%s\0' "$line"
  done
}

run_parallel() {
  local par="$1"
  # Use xargs -0 so each JSON object is passed as a single arg ($1)
  xargs -0 -n1 -P "$par" bash -c 'download_one "$1"' _
}

if [[ "$DRYRUN" -eq 1 ]]; then
  jq -c '.' "$OUTDIR/urls.jsonl" | emit_nul | run_parallel 1
else
  jq -c '.' "$OUTDIR/urls.jsonl" | emit_nul | run_parallel "$PARALLEL"
fi

echo "✅ Done. Files saved under: $OUTDIR"

