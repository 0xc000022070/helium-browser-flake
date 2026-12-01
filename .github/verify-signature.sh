#!/usr/bin/env bash
set -euo pipefail

app="$1/Applications/Helium.app"

/usr/bin/codesign --verify --deep --strict "$app"

info="$(/usr/bin/codesign --display --verbose=4 "$app" 2>&1)"
echo "$info"

grep -q '^Authority=Developer ID Application: imput LLC (S4Q33XPHB4)$' <<<"$info"
grep -q '^TeamIdentifier=S4Q33XPHB4$' <<<"$info"

if grep -q 'Signature=adhoc' <<<"$info"; then
    echo "bundle is ad-hoc signed: the upstream signature was replaced" >&2
    exit 1
fi
