#!/usr/bin/env bash
set -euo pipefail

script_dir=$(dirname "${BASH_SOURCE[0]}")
cd "${script_dir}/.."

# Home Manager and Helium can leave state behind even when the test fails.
scratch=$(mktemp -d)
trap 'rm -rf -- "${scratch}"' EXIT
export HOME="${scratch}/home"
export XDG_CACHE_HOME="${HOME}/.cache"
export XDG_CONFIG_HOME="${HOME}/.config"
export XDG_DATA_HOME="${HOME}/.local/share"
export XDG_STATE_HOME="${HOME}/.local/state"
mkdir -p "${HOME}"

activation=$(nix build --impure --no-link --print-out-paths -f tests/e2e.nix activation)
"${activation}/activate" --driver-version 1

helium="${activation}/home-path/bin/helium"
platform=$(uname)
browser_args=(--headless --disable-gpu --no-first-run)
if [[ "${platform}" == Darwin ]]; then
    config_dir="${HOME}/Library/Application Support/net.imput.helium"
    browser_args+=(--use-mock-keychain)
else
    config_dir="${HOME}/.config/net.imput.helium"
fi

extension_id=ldpochfccmkkmhdbclfhpagapcfdljkj

check_state() {
    jq -e '
        if .helium.browser.layout != 2 or .helium.noise.enabled != true or .browser.show_home_button != false then
            error("Unexpected saved preferences: " + ({layout: .helium.browser.layout, noise: .helium.noise.enabled, homeButton: .browser.show_home_button} | tostring))
        else true end
    ' "${config_dir}/Default/Preferences"
    jq -e '.helium.crash_reporting.mode == -1 or error("Unexpected crash reporting mode")' "${config_dir}/Local State"
}

check_state
[[ -f "${config_dir}/External Extensions/${extension_id}.json" ]]

"${helium}" --version

# The render check launches the browser too. Give the extension check its
# own copy of the provisioned inputs so it observes a fresh download.
extension_profile="${scratch}/extension-profile"
mkdir -p "${extension_profile}/Default"
cp "${config_dir}/Default/Preferences" "${extension_profile}/Default/Preferences"
cp -RL "${config_dir}/External Extensions" "${extension_profile}/External Extensions"

page="${scratch}/page.html"
echo '<p>helium-flake-marker</p>' >"${page}"
"${helium}" "${browser_args[@]}" --dump-dom "file://${page}" | grep -F helium-flake-marker

check_state

python=$(nix build --impure --no-link --print-out-paths -f tests/e2e.nix python)
"${python}/bin/python" .github/wait-for-extension.py "${extension_profile}/Default" "${extension_id}" \
    "${helium}" "${browser_args[@]}" --user-data-dir="${extension_profile}" --extensions-update-frequency=10 about:blank
