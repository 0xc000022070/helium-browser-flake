#!/usr/bin/env bash
set -euo pipefail

ci=false
only_check=false
for arg in "$@"; do
    case "$arg" in
    --ci) ci=true ;;
    --only-check) only_check=true ;;
    esac
done

cd "$(dirname "$0")/.."

signing_key=.github/helium-signing-key.asc
signing_fingerprint=BE677C1989D35EAB2C5F26C9351601AD01D6378E

workdir=$(mktemp -d)
trap 'rm -rf "$workdir"' EXIT

output() {
    if $ci; then
        echo "$1" >>"$GITHUB_OUTPUT"
    fi
}

asset_name() {
    os=$1 arch=$2 version=$3

    if [ "$os" = "linux" ]; then
        echo "helium-$version-${arch}_linux.tar.xz"
    else
        echo "helium_${version}_$arch-macos.dmg"
    fi
}

asset_field() {
    jq -r --arg name "$2" --arg field "$3" '.assets[] | select(.name == $name) | .[$field] // empty' <<<"$1"
}

verify_signature() {
    file=$1 signature=$2

    export GNUPGHOME="$workdir/gnupg"
    install -d -m 700 "$GNUPGHOME"
    gpg --batch --quiet --import "$signing_key"

    gpg --batch --status-fd 1 --verify "$signature" "$file" 2>/dev/null |
        grep -q "^\[GNUPG:\] VALIDSIG .* $signing_fingerprint\$"
}

commit_parts=()

update_os() {
    os=$1
    shift

    release=$(gh api "repos/imputnet/helium-$os/releases/latest")
    version=$(jq -r '.tag_name' <<<"$release")

    archs=

    for target in "$@"; do
        system=${target%%:*}
        arch=${target##*:}

        local_version=$(jq -r --arg system "$system" '.[$system].version' sources.json)
        echo "Checking $system... local=$local_version remote=$version"

        if [ "$local_version" = "$version" ]; then
            continue
        fi

        name=$(asset_name "$os" "$arch" "$version")
        url=$(asset_field "$release" "$name" browser_download_url)
        digest=$(asset_field "$release" "$name" digest)

        if [ -z "$url" ] || [ -z "$digest" ]; then
            echo "$name is not published with a digest yet, skipping $system" >&2
            continue
        fi

        if $only_check; then
            output "should_update=true"
            exit 0
        fi

        sha256=${digest#sha256:}

        if [ "$os" = "linux" ]; then
            signature_url=$(asset_field "$release" "$name.asc" browser_download_url)
            curl -fsSL "$url" -o "$workdir/$name"
            curl -fsSL "$signature_url" -o "$workdir/$name.asc"

            echo "$sha256  $workdir/$name" | sha256sum --check --quiet

            if ! verify_signature "$workdir/$name" "$workdir/$name.asc"; then
                echo "$name is not signed by $signing_fingerprint" >&2
                exit 1
            fi

            rm "$workdir/$name"
        fi

        hash="sha256-$(printf '%b' "$(sed 's/../\\x&/g' <<<"$sha256")" | base64 -w0)"
        chromium_version=$(curl -fsSL "https://raw.githubusercontent.com/imputnet/helium/${version%.*}/chromium_version.txt")

        jq --arg system "$system" --arg version "$version" --arg url "$url" --arg hash "$hash" \
            --arg chromium "$chromium_version" \
            '.[$system] = {version: $version, url: $url, hash: $hash, chromiumVersion: $chromium}' sources.json >sources.json.tmp
        mv sources.json.tmp sources.json

        echo "$system was updated to $version"
        archs="${archs:+$archs && }${system%%-*}"
    done

    if [ -n "$archs" ]; then
        commit_parts+=("$os @ $archs to $version")
    fi
}

update_os linux x86_64-linux:x86_64 aarch64-linux:arm64
update_os macos aarch64-darwin:arm64

if $only_check; then
    output "should_update=false"
    exit 0
fi

if [ ${#commit_parts[@]} -gt 0 ]; then
    message="chore(update): ${commit_parts[0]}"
    for part in "${commit_parts[@]:1}"; do
        message="$message and $part"
    done

    echo "$message"
    output "commit_message=$message"
fi
