{
  self,
  pkgs,
  home-manager,
}: let
  placeholder = "/helium-test-home";
  activation = name: preferenceMode: layout: settings: let
    home = home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      modules = [
        self.homeModules.default
        {
          home = {
            username = "testuser";
            homeDirectory = placeholder;
            stateVersion = "26.05";
          };

          programs.helium-browser = {
            enable = true;
            package = null;
            configDirectory = "${placeholder}/helium";
            localState.test.mode = "managed";
            profiles = {
              default = {
                appearance.layout = layout;
                inherit preferenceMode settings;
              };
              managed.appearance.layout = "vertical";
            };
          };
        }
      ];
    };
  in
    pkgs.writeText "helium-${name}-activation" home.config.home.activation.helium-browser.data;

  initial = activation "initial" "seed" "compact" {
    browser = {
      page = "initial";
      removedDefault = true;
    };
  };
  changed = activation "changed" "seed" "vertical" {
    browser = {
      page = "initial";
      extra = null;
    };
  };
  managedWithDefault = activation "managed-with-default" "managed" "classic" {
    browser.managedOnly = "nix";
  };
  managedWithoutDefault = activation "managed-without-default" "managed" "classic" {};
  record = builtins.hashString "sha256" "default";
  pgrep = pkgs.writeShellScript "helium-fixture-pgrep" "exit 1";
  preferencePython = pkgs.python3.withPackages (ps: [ps.simplejson]);
in
  pkgs.runCommand "helium-preference-seeding" {
    nativeBuildInputs = [pkgs.jq];
  } ''
    activate() {
      # Run the activation step without querying host processes in the sandbox.
      {
        echo 'run() { "$@"; }'
        sed -e "s|${placeholder}|''${TMPDIR}/home|g" \
          -e "s|--pgrep [^ ]* |--pgrep ${pgrep} |" "$1"
      } >"''${TMPDIR}/activate"
      ${pkgs.runtimeShell} -e "''${TMPDIR}/activate"
    }

    preferences="''${TMPDIR}/home/helium/Default/Preferences"
    managed="''${TMPDIR}/home/helium/managed/Preferences"
    localState="''${TMPDIR}/home/helium/Local State"
    state="''${TMPDIR}/home/helium/.helium-browser-flake/${record}.json"
    activate ${initial}
    jq -e '.helium.browser.layout == 1 and .browser.page == "initial"' "''${preferences}"

    echo '{"helium":{"browser":{"layout":0}},"browser":{"page":"edited","removedDefault":false},"userOwned":[1,2]}' >"''${preferences}"
    echo '{"helium":{"browser":{"layout":0}},"userOwned":true}' >"''${managed}"
    echo '{"test":{"mode":"edited"},"userOwned":true}' >"''${localState}"
    activate ${initial}
    jq -e '.helium.browser.layout == 0 and .browser.page == "edited"' "''${preferences}"
    jq -e '.helium.browser.layout == 2 and .userOwned' "''${managed}"
    jq -e '.test.mode == "managed" and .userOwned' "''${localState}"

    cp "''${state}" "''${TMPDIR}/state-before"
    cp "''${preferences}" "''${TMPDIR}/preferences-before"
    printf 'invalid JSON' >"''${preferences}"
    if activate ${changed}; then
      echo "seeding unexpectedly accepted malformed preferences" >&2
      exit 1
    fi
    cmp "''${state}" "''${TMPDIR}/state-before"
    actual=$(cat "''${preferences}")
    test "''${actual}" = 'invalid JSON'

    cp "''${TMPDIR}/preferences-before" "''${preferences}"
    mv "''${state}" "''${TMPDIR}/state-saved"
    mkdir "''${state}"
    if activate ${changed}; then
      echo "seeding unexpectedly accepted a directory as its state destination" >&2
      exit 1
    fi
    cmp "''${preferences}" "''${TMPDIR}/preferences-before"
    rmdir "''${state}"
    mv "''${TMPDIR}/state-saved" "''${state}"
    activate ${changed}
    jq -e '
      .helium.browser.layout == 2 and .browser.page == "edited"
      and .browser.removedDefault == false and (.browser | has("extra"))
      and .browser.extra == null and .userOwned == [1,2]
    ' "''${preferences}"
    jq -e '.[0] == "seed" and (.[2] | .helium.browser.layout == 2 and (.browser | has("removedDefault") | not))' "''${state}"

    activate ${managedWithDefault}
    jq -e '.helium.browser.layout == 0 and .browser.managedOnly == "nix"' "''${preferences}"

    # Returning to the same seed declaration must use the active mode record.
    activate ${changed}
    jq -e '.helium.browser.layout == 2' "''${preferences}"
    jq '.browser.managedOnly = "edited"' "''${preferences}" >"''${TMPDIR}/edited"
    mv "''${TMPDIR}/edited" "''${preferences}"
    activate ${managedWithoutDefault}
    jq -e '.helium.browser.layout == 0 and .browser.managedOnly == "edited"' "''${preferences}"

    # Legacy managed records still remove leaves they previously owned.
    echo '{"browser":{"managedOnly":"nix"}}' >"''${state}"
    activate ${managedWithoutDefault}
    jq -e '.browser | has("managedOnly") | not' "''${preferences}"
    ${pkgs.lib.getExe' preferencePython "python3"} -I \
      ${./preference-recovery.py} ${../hm-module/reconcile-preferences.py}
    # The Nix builder supplies the output path.
    # shellcheck disable=SC2154
    touch "''${out}"
  ''
