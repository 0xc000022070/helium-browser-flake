#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

activation=$(nix build --impure --no-link --print-out-paths -f tests/darwin-e2e.nix)
"$activation/activate"

helium="$activation/home-path/bin/helium"
config_dir="$HOME/Library/Application Support/net.imput.helium"

check_state() {
    jq -e '.helium.browser.layout == 2 and .helium.noise.enabled and .browser.show_home_button == false' \
        "$config_dir/Default/Preferences"
    jq -e '.helium.crash_reporting.mode == -1' "$config_dir/Local State"
}

check_state
test -f "$config_dir/External Extensions/ldpochfccmkkmhdbclfhpagapcfdljkj.json"

"$helium" --version

page=$(mktemp -d)/page.html
echo '<p>helium-flake-marker</p>' >"$page"
"$helium" --headless --disable-gpu --dump-dom "file://$page" | grep -F helium-flake-marker

check_state
