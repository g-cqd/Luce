#!/usr/bin/env bash
# check-previews.sh — scan Luce/**/*.swift for SwiftUI `View`-conforming types
# that have no sibling `+Previews.swift` file, and for +Previews files that
# contain no `#Preview` macro invocation.
#
# Phase 0: advisory — prints offenders, always exits 0.
# Phase 6: promoted to a build-phase gate — exits 1 on any offender.
#
# Usage:
#   scripts/check-previews.sh                # advisory
#   scripts/check-previews.sh --strict       # exit 1 on any offender
#
# The script is intentionally dependency-free (pure POSIX + grep / find) so it
# can run in Xcode's Run Script build phase without installing tooling.

set -u

STRICT=0
if [ "${1:-}" = "--strict" ]; then
    STRICT=1
fi

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_ROOT="$REPO_ROOT/Luce"

if [ ! -d "$APP_ROOT" ]; then
    echo "check-previews: $APP_ROOT not found"
    exit 0
fi

missing_previews=0
empty_previews=0

# 1. Every View struct outside +Previews.swift must have a sibling Previews file.
while IFS= read -r file; do
    case "$file" in
        *"+Previews.swift") continue ;;
        *"/Previews/"*) continue ;;
        *"Fixtures/"*) continue ;;
    esac

    # Only consider files that actually declare `: View` on a struct.
    if ! grep -Eq '^(public +|internal +)?struct [A-Za-z_][A-Za-z0-9_]*[^{]*: *View\b' "$file"; then
        continue
    fi

    base="${file%.swift}"
    sibling="${base}+Previews.swift"
    if [ ! -f "$sibling" ]; then
        echo "MISSING PREVIEW: $file"
        missing_previews=$((missing_previews + 1))
    fi
done < <(find "$APP_ROOT" -type f -name "*.swift")

# 2. Every +Previews.swift file must contain at least one `#Preview`.
while IFS= read -r file; do
    if ! grep -q '#Preview' "$file"; then
        echo "EMPTY +Previews: $file"
        empty_previews=$((empty_previews + 1))
    fi
done < <(find "$APP_ROOT" -type f -name "*+Previews.swift")

total=$((missing_previews + empty_previews))
echo ""
echo "check-previews: $missing_previews view(s) missing a +Previews file, $empty_previews empty +Previews file(s)."

if [ "$STRICT" -eq 1 ] && [ "$total" -gt 0 ]; then
    exit 1
fi
exit 0
