# helium-browser-flake

Nix flake for [Helium](https://helium.computer), the privacy-focused Chromium browser: upstream binaries for Linux and macOS, plus a Home Manager module that declares profile preferences.

- **Platforms**: `x86_64-linux`, `aarch64-linux`, `aarch64-darwin`.
- **Automated**: an hourly workflow tracks `imputnet/helium-linux` and `imputnet/helium-macos` independently, builds the new release on all three platforms and commits only when every build passes.
- **Verified**: Linux tarballs are checked against Helium's GPG signing key before their hash is recorded. The macOS bundle is never modified, so it keeps the upstream Developer ID signature and notarization; CI asserts that on every change.
- **Declarative**: layout, toolbar, privacy and service preferences, extensions, flags and environment through `programs.helium-browser`.

## Try it

```sh
nix run github:0xc000022070/helium-browser-flake
```

## Installation

```nix
{
  inputs.helium-browser = {
    url = "github:0xc000022070/helium-browser-flake";
    inputs = {
      nixpkgs.follows = "nixpkgs";
      home-manager.follows = "home-manager";
    };
  };
}
```

### Home Manager

```nix
{inputs, ...}: {
  imports = [inputs.helium-browser.homeModules.default];

  programs.helium-browser = {
    enable = true;

    profiles.default = {
      appearance.layout = "vertical";
      privacy.globalPrivacyControl = true;
      settings.browser.show_home_button = false;
    };
  };
}
```

Complete configurations live in [examples/](./examples); each one is the input of a test.

### Package only

```nix
# NixOS
environment.systemPackages = [inputs.helium-browser.packages.${pkgs.stdenv.hostPlatform.system}.default];

# or through the overlay, as pkgs.helium
nixpkgs.overlays = [inputs.helium-browser.overlays.default];
```

The package takes `commandLineArgs`, `environment` and `enablePrivateDesktopEntry`:

```nix
pkgs.helium.override {
  commandLineArgs = ["--enable-features=WaylandWindowDecorations"];
}
```

## Options

All under `programs.helium-browser`.

| Option | Description |
| --- | --- |
| `enable` | Install and configure Helium. |
| `package` | Package to wrap. `null` manages the configuration only. |
| `finalPackage` | Read-only; the package with flags and environment applied. |
| `configDirectory` | User-data directory. `~/.config/net.imput.helium` on Linux, `~/Library/Application Support/net.imput.helium` on macOS. |
| `commandLineArgs` | Flags passed on every launch through `helium`. |
| `environment` | Environment variables set by the launcher. |
| `extensions` | `{id, updateUrl}` or `{id, crxPath, version}`; installed on the next start. Web Store extensions go through Helium's extension proxy, which installs nothing until Helium services are accepted in the browser; a profile with `services.enable` or `services.extensionProxy` set to `false` switches the default `updateUrl` to the Chrome Web Store. |
| `dictionaries` | Chromium-format dictionaries. |
| `nativeMessagingHosts` | Packages providing native messaging hosts. |
| `profiles.<name>.path` | Profile directory; `default` maps to `Default`. |
| `profiles.<name>.preferenceMode` | `managed` by default. Set to `seed` to apply each preference as a default when its declaration is added or changed. |
| `profiles.<name>.appearance` | `layout` (`classic`, `compact`, `vertical`, `dynamic`), `verticalTabsRight`, `zenMode`, `zenModeSidebarPinned`, `zenModeTopChromePinned`, `centeredLocationBar`, `minimalLocationBar`, `roundedFrame`, `nativeFrameMaterials`. |
| `profiles.<name>.toolbar` | `showBackButton`, `showReloadButton`, `showAvatarButton`, `showExtensionsButton`, `showMenuButton`, `showMediaButton`, `showZoomIndicator`, `showVerticalTabsCollapseButton`, `showDynamicNewTabButton`. |
| `profiles.<name>.behavior` | `newTabNextToActive`, `mruTabCycling`, `shiftRightClickContextMenu`, `copyPageUrlShortcut`, `verticalCollapseShortcut`. |
| `profiles.<name>.privacy` | `noise`, `globalPrivacyControl`. |
| `profiles.<name>.services` | `enable`, `bangs`, `extensionProxy`, `spellcheck`, `browserUpdates`, `ublockAssets`, `originOverride`. |
| `profiles.<name>.settings` | Any other key of the profile's `Preferences` file. Wins over the typed options. |
| `localState` | Raw keys of the root `Local State` file. |
| `crashReporting` | `disabled`, `ask` or `automatic`. |
| `enablePrivateDesktopEntry` | Extra desktop entry that opens an incognito window (Linux). |
| `setAsDefaultBrowser` | XDG MIME associations and `BROWSER` (Linux). |

Every typed option defaults to `null`, which leaves the preference to Helium.

## State model

Helium keeps Chromium state: one `Preferences` JSON file per profile and a root `Local State`. The browser rewrites both, so they cannot be read-only links into the Nix store.

On activation the module merges the declared leaves into managed profiles and Local State and records which leaves it wrote. A leaf removed from the configuration is deleted from the file on the next activation. Everything undeclared, such as history, sessions, bookmarks and extension state, stays owned by the browser.

Set `profiles.default.preferenceMode = "seed";` to apply typed and raw settings
as profile defaults. The first activation in seed mode applies all declared
leaves. Later activations apply new or changed declarations, preserve browser
edits to other preferences, and leave in place the current values of removed
defaults. Switching modes applies the new declaration and starts a fresh
record of managed or seeded values. Each profile can select its own mode, and
Local State remains managed.

Activation records pending updates before replacing Preferences. A retry
finishes an applied update without rewriting Preferences, or retries an
update whose input is still present. If Helium changed the file in between,
activation keeps the current file and prints a recovery command for that
pending update. Run the command with Helium closed to accept the current
file. Managed settings still apply on the next activation. Resolve any
pending update before moving the declared profile to a different path.

Activation serializes writes from multiple activations. Helium manages its own
writes, so keep it closed while activating. If Helium is already running,
close it and activate again.

## macOS

The app is installed unmodified at `Applications/Helium.app`. `commandLineArgs` and `environment` apply when Helium is started through the `helium` launcher; a launch from Finder, Spotlight or the Dock starts the bare app, which still reads the same profile directory. `setAsDefaultBrowser` is not available.

Helium downloads declared Web Store extensions after launch. On macOS, enable each
newly installed extension once in Helium when prompted, or from
`chrome://extensions`. Helium manages later updates. Setting
`profiles.default.services.extensionProxy = false` selects the direct Web Store
URL for declarations that use the default `updateUrl`.

## NixOS module

`nixosModules.default` installs Helium system-wide and manages enterprise policies. See [examples/04-nixos-policies.nix](examples/04-nixos-policies.nix).

| Option | Description |
| --- | --- |
| `programs.helium-browser.enable` | Install Helium and write the policies. |
| `programs.helium-browser.package` | Package to install; `null` when Home Manager installs it. |
| `programs.helium-browser.policies` | [Chromium policies](https://chromeenterprise.google/policies/), written to `/etc/chromium/policies/managed/helium.json`. |

Helium reads Chromium's policy directory, so Chromium on the same machine applies them too.

## Updating

`.github/update.sh` rewrites [sources.json](./sources.json) from the latest stable upstream releases. It needs `gh`, `jq`, `gpg` and `curl`.

```sh
.github/update.sh
nix flake check -L
```

## License

The flake is [MIT](./LICENSE). Helium itself is GPL-3.0.
