#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

activation=$(nix build --impure --no-link --print-out-paths -f tests/e2e.nix)
"$activation/activate"

helium="$activation/home-path/bin/helium"
if [ "$(uname)" = Darwin ]; then
    config_dir="$HOME/Library/Application Support/net.imput.helium"
else
    config_dir="$HOME/.config/net.imput.helium"
fi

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

if [ "$(uname)" = Linux ]; then
    "$helium" --headless --disable-gpu about:blank &
    browser=$!
    for _ in $(seq 90); do
        if [ -d "$config_dir/Default/Extensions/ldpochfccmkkmhdbclfhpagapcfdljkj" ]; then
            break
        fi
        sleep 1
    done
    kill "$browser"
    wait "$browser" || true
    test -d "$config_dir/Default/Extensions/ldpochfccmkkmhdbclfhpagapcfdljkj"
fi
