#!/usr/bin/env bash
# fetch-corpus.sh — fail-closed fetcher/verifier for the Luce test-image corpus.
#
# Reads LuceTests/CorpusManifest/manifest.json and, for every entry, downloads
#   <CORPUS_DIR>/<formatTags[0]>/<name>
# if it is absent, then verifies its sha256 against the manifest. Any checksum
# mismatch (a corrupt download, a tampered file, or a stale cached copy) is a
# FATAL, fail-closed error: the script prints a clear message and exits nonzero
# WITHOUT leaving a bad file where a test could pick it up.
#
# The corpus binaries live in a git-ignored directory (LuceTests/Corpus/); only
# the manifest is committed. Re-running is idempotent: already-present files are
# re-verified, never re-downloaded.
#
# Usage:
#   scripts/fetch-corpus.sh                 # download missing + verify all
#   scripts/fetch-corpus.sh --verify-only   # verify existing files only (no network)
#   scripts/fetch-corpus.sh --help
#
# Environment:
#   LUCE_CORPUS_DIR   override the corpus output directory
#                     (default: <repo>/LuceTests/Corpus)
#
# Exit status:
#   0  every manifest entry is present and its sha256 matches (PENDING entries skipped)
#   1  a checksum mismatch, a failed download, or a missing file (in --verify-only)

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MANIFEST="$REPO_ROOT/LuceTests/CorpusManifest/manifest.json"
CORPUS_DIR="${LUCE_CORPUS_DIR:-$REPO_ROOT/LuceTests/Corpus}"

VERIFY_ONLY=0
for arg in "$@"; do
    case "$arg" in
        --verify-only) VERIFY_ONLY=1 ;;
        -h|--help)
            sed -n '2,30p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
            exit 0 ;;
        *)
            echo "fetch-corpus: unknown argument '$arg' (try --help)" >&2
            exit 2 ;;
    esac
done

if [ ! -f "$MANIFEST" ]; then
    echo "fetch-corpus: manifest not found: $MANIFEST" >&2
    exit 2
fi

# --- pick a manifest reader (prefer python3, fall back to jq) ---
emit_records() {
    # Emits TAB-separated: name <TAB> url <TAB> sha256 <TAB> formatDir
    if command -v python3 >/dev/null 2>&1; then
        python3 - "$MANIFEST" <<'PY'
import json, sys
for e in json.load(open(sys.argv[1])):
    fmt = (e.get("formatTags") or ["misc"])[0]
    print("\t".join((e["name"], e["url"], e["sha256"], fmt)))
PY
    elif command -v jq >/dev/null 2>&1; then
        jq -r '.[] | [.name, .url, .sha256, (.formatTags[0] // "misc")] | @tsv' "$MANIFEST"
    else
        echo "fetch-corpus: need python3 or jq to read the manifest" >&2
        exit 2
    fi
}

# --- pick a sha256 tool ---
if command -v sha256sum >/dev/null 2>&1; then
    sha_of() { sha256sum "$1" | awk '{print $1}'; }
elif command -v shasum >/dev/null 2>&1; then
    sha_of() { shasum -a 256 "$1" | awk '{print $1}'; }
else
    echo "fetch-corpus: need sha256sum or shasum" >&2
    exit 2
fi

if [ "$VERIFY_ONLY" -eq 0 ] && ! command -v curl >/dev/null 2>&1; then
    echo "fetch-corpus: need curl to download (or use --verify-only)" >&2
    exit 2
fi

mkdir -p "$CORPUS_DIR"

# --- per-format tallies (parallel name/value strings; portable to bash 3.2) ---
FMTS=""
tally_add() { # $1=format $2=bucket(downloaded|verified|pending|failed)
    local key="$1:$2" line found=""
    local new=""
    while IFS= read -r line; do
        [ -z "$line" ] && continue
        if [ "${line%%=*}" = "$key" ]; then
            new="$new${key}=$(( ${line#*=} + 1 ))"$'\n'; found=1
        else
            new="$new$line"$'\n'
        fi
    done <<EOF
$TALLIES
EOF
    [ -z "$found" ] && new="$new${key}=1"$'\n'
    TALLIES="$new"
    case " $FMTS " in *" $1 "*) ;; *) FMTS="$FMTS $1" ;; esac
}
tally_get() { # $1=format $2=bucket
    local key="$1:$2" line
    while IFS= read -r line; do
        [ "${line%%=*}" = "$key" ] && { echo "${line#*=}"; return; }
    done <<EOF
$TALLIES
EOF
    echo 0
}
TALLIES=""

FATAL=0        # set on checksum mismatch (fail-closed)
SOFT_FAIL=0    # set on download error or missing-in-verify-only

fail_closed() {
    echo "" >&2
    echo "fetch-corpus: FAIL-CLOSED — $1" >&2
    echo "  expected sha256: $2" >&2
    echo "  actual   sha256: $3" >&2
    echo "  file: $4" >&2
    exit 1
}

total=0
while IFS=$'\t' read -r name url sha fmt; do
    [ -z "${name:-}" ] && continue
    total=$((total + 1))
    dest="$CORPUS_DIR/$fmt/$name"
    mkdir -p "$(dirname "$dest")"

    if [ "$sha" = "PENDING" ]; then
        echo "[$fmt] PENDING (skipped, not yet fetchable): $name" >&2
        tally_add "$fmt" pending
        continue
    fi

    if [ -f "$dest" ]; then
        actual="$(sha_of "$dest")"
        if [ "$actual" != "$sha" ]; then
            tally_add "$fmt" failed
            fail_closed "existing file checksum mismatch: $fmt/$name" "$sha" "$actual" "$dest"
        fi
        tally_add "$fmt" verified
        continue
    fi

    if [ "$VERIFY_ONLY" -eq 1 ]; then
        echo "[$fmt] MISSING (verify-only): $name" >&2
        tally_add "$fmt" failed
        SOFT_FAIL=1
        continue
    fi

    # download to a temp file, verify, then atomically move into place
    tmp="$dest.part.$$"
    if ! curl -fsSL --retry 3 --retry-delay 2 -m 600 -o "$tmp" "$url"; then
        echo "[$fmt] DOWNLOAD FAILED: $name  <= $url" >&2
        rm -f "$tmp"
        tally_add "$fmt" failed
        SOFT_FAIL=1
        continue
    fi
    actual="$(sha_of "$tmp")"
    if [ "$actual" != "$sha" ]; then
        rm -f "$tmp"          # never leave a bad file where a test could read it
        tally_add "$fmt" failed
        fail_closed "downloaded file checksum mismatch: $fmt/$name" "$sha" "$actual" "$url"
    fi
    mv "$tmp" "$dest"
    echo "[$fmt] downloaded $name ($actual)"
    tally_add "$fmt" downloaded
done < <(emit_records)

# --- summary ---
echo ""
echo "=== corpus summary ($([ "$VERIFY_ONLY" -eq 1 ] && echo verify-only || echo fetch)) ==="
echo "corpus dir: $CORPUS_DIR"
printf "%-8s %10s %10s %9s %8s\n" format downloaded verified pending failed
for fmt in $FMTS; do
    printf "%-8s %10s %10s %9s %8s\n" "$fmt" \
        "$(tally_get "$fmt" downloaded)" \
        "$(tally_get "$fmt" verified)" \
        "$(tally_get "$fmt" pending)" \
        "$(tally_get "$fmt" failed)"
done
echo "manifest entries: $total"

if [ "$SOFT_FAIL" -ne 0 ] || [ "$FATAL" -ne 0 ]; then
    echo "fetch-corpus: completed WITH ERRORS (see above)" >&2
    exit 1
fi
echo "fetch-corpus: OK — all present entries verified."
