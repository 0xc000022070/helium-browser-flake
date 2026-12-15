{self}: {
  config,
  pkgs,
  lib,
  ...
}: let
  inherit (lib) mkDefault mkIf mkOption types;

  cfg = config.programs.helium-browser;
  jsonFormat = pkgs.formats.json {};
  jsonObjectType = types.addCheck jsonFormat.type builtins.isAttrs;

  pruneEmpty = value:
    if builtins.isAttrs value
    then
      lib.filterAttrs
      (_: child: child != null && child != {})
      (lib.mapAttrs (_: child: pruneEmpty child) value)
    else value;

  mkNullableOption = type: description:
    mkOption {
      type = types.nullOr type;
      default = null;
      inherit description;
    };

  layoutValues = {
    classic = 0;
    compact = 1;
    vertical = 2;
    dynamic = 3;
  };

  crashReportingValues = {
    disabled = -1;
    ask = 0;
    automatic = 1;
  };

  profileType = types.submodule ({name, ...}: {
    options = {
      path = mkOption {
        type = types.addCheck (types.strMatching "[^/]+") (path: path != "." && path != "..");
        default =
          if name == "default"
          then "Default"
          else name;
        description = "Directory name below the Helium user-data directory.";
      };

      settings = mkOption {
        type = jsonObjectType;
        default = {};
        description = "Raw preferences recursively merged after typed Helium options.";
      };

      preferenceMode = mkOption {
        type = types.enum ["managed" "seed"];
        default = "managed";
        description = ''
          Managed preferences are reapplied on activation and removed when
          dropped from the declaration. Seed preferences are applied when each
          declared value is added or changed. Later browser edits and values
          whose defaults are removed are preserved in seed mode.
        '';
      };

      appearance = {
        layout = mkNullableOption (types.enum (builtins.attrNames layoutValues)) "Browser layout.";
        verticalTabsRight = mkNullableOption types.bool "Place vertical tabs on the right.";
        zenMode = mkNullableOption types.bool "Enable Helium zen mode.";
        zenModeSidebarPinned = mkNullableOption types.bool "Keep the sidebar pinned in zen mode.";
        zenModeTopChromePinned = mkNullableOption types.bool "Keep top chrome pinned in zen mode.";
        centeredLocationBar = mkNullableOption types.bool "Center the location bar.";
        minimalLocationBar = mkNullableOption types.bool "Use the minimal location bar.";
        roundedFrame = mkNullableOption types.bool "Use rounded web-content framing.";
        nativeFrameMaterials = mkNullableOption types.bool "Use native frame materials.";
      };

      toolbar = {
        showBackButton = mkNullableOption types.bool "Show the Back button.";
        showReloadButton = mkNullableOption types.bool "Show the Reload button.";
        showAvatarButton = mkNullableOption types.bool "Show the profile avatar button.";
        showExtensionsButton = mkNullableOption types.bool "Show the extensions button.";
        showMenuButton = mkNullableOption types.bool "Show the application menu button.";
        showMediaButton = mkNullableOption types.bool "Show the media controls button.";
        showZoomIndicator = mkNullableOption types.bool "Show the page zoom indicator.";
        showVerticalTabsCollapseButton = mkNullableOption types.bool "Show the vertical-tabs collapse button.";
        showDynamicNewTabButton = mkNullableOption types.bool "Show the dynamic new-tab button.";
      };

      behavior = {
        newTabNextToActive = mkNullableOption types.bool "Open new tabs beside the active tab.";
        mruTabCycling = mkNullableOption types.bool "Cycle tabs in most-recently-used order.";
        shiftRightClickContextMenu = mkNullableOption types.bool "Use Shift+right-click for the native context menu.";
        copyPageUrlShortcut = mkNullableOption types.bool "Enable Helium's copy-page-URL shortcut.";
        verticalCollapseShortcut = mkNullableOption types.bool "Enable the vertical-tabs collapse shortcut.";
      };

      privacy = {
        noise = mkNullableOption types.bool "Enable Helium fingerprinting noise.";
        globalPrivacyControl = mkNullableOption types.bool "Send the Global Privacy Control signal.";
      };

      services = {
        enable = mkNullableOption types.bool "Enable Helium network services.";
        bangs = mkNullableOption types.bool "Enable native search bangs.";
        extensionProxy = mkNullableOption types.bool "Enable Helium's extension download proxy.";
        spellcheck = mkNullableOption types.bool "Enable spellcheck dictionary downloads.";
        browserUpdates = mkNullableOption types.bool "Enable browser update checks.";
        ublockAssets = mkNullableOption types.bool "Enable uBlock asset updates.";
        originOverride = mkNullableOption types.str "Override the Helium services origin.";
      };
    };
  });

  defaultPackage = self.packages.${pkgs.stdenv.hostPlatform.system}.default;

  servicesDisabled =
    lib.any (profile: profile.services.enable == false || profile.services.extensionProxy == false)
    (builtins.attrValues cfg.profiles);

  webStoreUpdateUrl =
    if servicesDisabled
    then "https://clients2.google.com/service/update2/crx?prodversion=${cfg.package.chromiumVersion or defaultPackage.chromiumVersion}"
    else "https://update-url-to-be-replaced.qjz9zk";

  extensionType = types.submodule {
    options = {
      id = mkOption {
        type = types.strMatching "[a-p]{32}";
        description = "Chromium extension ID.";
      };
      updateUrl = mkOption {
        type = types.str;
        default = webStoreUpdateUrl;
        defaultText = lib.literalMD "Helium's extension proxy, or the Chrome Web Store when a profile disables services or the extension proxy";
        description = "Extension update manifest URL. Helium routes the default proxy URL through its services, which need the user's consent in Helium; with services or the extension proxy disabled in any declared profile, the default asks the Chrome Web Store directly.";
      };
      crxPath = mkOption {
        type = types.nullOr types.path;
        default = null;
        description = "Local CRX file.";
      };
      version = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "Version of a local CRX file.";
      };
    };
  };

  profileSettings = profile:
    lib.recursiveUpdate
    (pruneEmpty {
      helium = {
        browser = {
          layout =
            if profile.appearance.layout == null
            then null
            else layoutValues.${profile.appearance.layout};
          vertical_right_aligned = profile.appearance.verticalTabsRight;
          zen_mode = profile.appearance.zenMode;
          zen_mode_sidebar_pinned = profile.appearance.zenModeSidebarPinned;
          zen_mode_top_chrome_pinned = profile.appearance.zenModeTopChromePinned;
          centered_location_bar = profile.appearance.centeredLocationBar;
          minimal_location_bar = profile.appearance.minimalLocationBar;
          rounded_frame = profile.appearance.roundedFrame;
          native_frame_materials = profile.appearance.nativeFrameMaterials;
          show_back_button = profile.toolbar.showBackButton;
          show_reload_button = profile.toolbar.showReloadButton;
          show_avatar_button = profile.toolbar.showAvatarButton;
          show_extensions_button = profile.toolbar.showExtensionsButton;
          show_menu_button = profile.toolbar.showMenuButton;
          show_media_button = profile.toolbar.showMediaButton;
          show_zoom_indicator = profile.toolbar.showZoomIndicator;
          show_vertical_tabs_collapse_button = profile.toolbar.showVerticalTabsCollapseButton;
          show_dynamic_new_tab_button = profile.toolbar.showDynamicNewTabButton;
          new_tab_next_to_active = profile.behavior.newTabNextToActive;
          mru_tab_cycling = profile.behavior.mruTabCycling;
          shift_right_click_context_menu = profile.behavior.shiftRightClickContextMenu;
        };
        settings = {
          a11y.copy_page_url_shortcut = profile.behavior.copyPageUrlShortcut;
          behavior.vertical_collapse_shortcut = profile.behavior.verticalCollapseShortcut;
        };
        noise.enabled = profile.privacy.noise;
        global_privacy_control = profile.privacy.globalPrivacyControl;
        services = {
          enabled = profile.services.enable;
          bangs = profile.services.bangs;
          ext_proxy = profile.services.extensionProxy;
          spellcheck_files = profile.services.spellcheck;
          browser_updates = profile.services.browserUpdates;
          ublock_assets = profile.services.ublockAssets;
          origin_override = profile.services.originOverride;
        };
      };
    })
    profile.settings;

  localStateSettings =
    lib.recursiveUpdate
    (lib.optionalAttrs (cfg.crashReporting != null) {
      helium.crash_reporting.mode = crashReportingValues.${cfg.crashReporting};
    })
    cfg.localState;

  relativeConfigDirectory = lib.removePrefix "${config.home.homeDirectory}/" cfg.configDirectory;

  extensionFile = extension: {
    name = "${relativeConfigDirectory}/External Extensions/${extension.id}.json";
    value.text = builtins.toJSON (
      if extension.crxPath == null
      then {external_update_url = extension.updateUrl;}
      else {
        external_crx = toString extension.crxPath;
        external_version = extension.version;
      }
    );
  };

  dictionaryFile = dictionary: {
    name = "${relativeConfigDirectory}/Dictionaries/${dictionary.passthru.dictFileName}";
    value.source = dictionary;
  };

  nativeMessagingHosts = pkgs.symlinkJoin {
    name = "helium-native-messaging-hosts";
    paths = cfg.nativeMessagingHosts;
  };

  configuredPackage =
    if cfg.package == null
    then null
    else
      cfg.package.override {
        commandLineArgs = ["--user-data-dir=${cfg.configDirectory}"] ++ cfg.commandLineArgs;
        inherit (cfg) environment enablePrivateDesktopEntry;
      };

  pgrep =
    if pkgs.stdenv.hostPlatform.isDarwin
    then "/usr/bin/pgrep"
    else "${pkgs.procps}/bin/pgrep";

  processName =
    if pkgs.stdenv.hostPlatform.isDarwin
    then "Helium"
    else "helium";

  preferencePerl = pkgs.perl.withPackages (ps: [ps.CpanelJSONXS]);

  preferencePlan = pkgs.writeText "helium-preference-plan.json" (builtins.toJSON (
    lib.mapAttrsToList (name: profile: {
      target = "${profile.path}/Preferences";
      state = builtins.hashString "sha256" name;
      mode = profile.preferenceMode;
      desired = profileSettings profile;
    })
    cfg.profiles
    ++ lib.optional (localStateSettings != {}) {
      target = "Local State";
      state = "local-state";
      mode = "local-state";
      desired = localStateSettings;
    }
  ));

  mimeAssociations = builtins.listToAttrs (map (mime: {
      name = mime;
      value = mkDefault "helium.desktop";
    }) [
      "application/json"
      "application/pdf"
      "application/xhtml+xml"
      "text/html"
      "text/xml"
      "x-scheme-handler/http"
      "x-scheme-handler/https"
    ]);
in {
  options.programs.helium-browser = {
    enable = lib.mkEnableOption "Helium Browser";

    package = mkOption {
      type = types.nullOr types.package;
      default = defaultPackage;
      defaultText = "helium-browser-flake.packages.\${pkgs.system}.default";
      description = "Helium package to install and configure.";
    };

    finalPackage = mkOption {
      type = types.nullOr types.package;
      readOnly = true;
      description = "Helium package after applying module wrappers.";
    };

    configDirectory = mkOption {
      type = types.str;
      default =
        if pkgs.stdenv.hostPlatform.isDarwin
        then "${config.home.homeDirectory}/Library/Application Support/net.imput.helium"
        else "${config.xdg.configHome}/net.imput.helium";
      defaultText = lib.literalExpression ''"${config.xdg.configHome}/net.imput.helium"'';
      description = "Helium user-data directory managed by this module.";
    };

    commandLineArgs = mkOption {
      type = types.listOf types.str;
      default = [];
      description = "Additional Helium command-line arguments.";
    };

    environment = mkOption {
      type = types.attrsOf types.str;
      default = {};
      description = "Environment variables set by the Helium launcher.";
    };

    extensions = mkOption {
      type = types.listOf extensionType;
      default = [];
      description = "External extensions installed into the Helium user-data directory.";
    };

    dictionaries = mkOption {
      type = types.listOf types.package;
      default = [];
      description = "Chromium-format dictionaries to install.";
    };

    nativeMessagingHosts = mkOption {
      type = types.listOf types.package;
      default = [];
      description = "Native messaging host packages to expose to Helium.";
    };

    profiles = mkOption {
      type = types.attrsOf profileType;
      default = {default = {};};
      description = "Helium profiles with declaratively reconciled preferences.";
    };

    localState = mkOption {
      type = jsonObjectType;
      default = {};
      description = "Raw values recursively merged into Helium's Local State file.";
    };

    crashReporting = mkOption {
      type = types.nullOr (types.enum (builtins.attrNames crashReportingValues));
      default = null;
      description = "Global crash-reporting mode.";
    };

    enablePrivateDesktopEntry = mkOption {
      type = types.bool;
      default = false;
      description = "Install a separate private-session desktop entry.";
    };

    setAsDefaultBrowser = mkOption {
      type = types.bool;
      default = false;
      description = "Set Helium as the default browser through XDG MIME associations.";
    };
  };

  config = mkIf cfg.enable {
    assertions =
      [
        {
          assertion = lib.hasPrefix "${config.home.homeDirectory}/" cfg.configDirectory;
          message = "programs.helium-browser.configDirectory must be inside home.homeDirectory";
        }
        {
          assertion = lib.allUnique (lib.mapAttrsToList (_: profile: profile.path) cfg.profiles);
          message = "programs.helium-browser.profiles must use distinct profile paths";
        }
        {
          assertion = cfg.package != null || (cfg.commandLineArgs == [] && cfg.environment == {});
          message = "commandLineArgs and environment require programs.helium-browser.package";
        }
      ]
      ++ map (extension: {
        assertion = extension.crxPath == null || extension.version != null;
        message = "A Helium extension with crxPath requires version";
      })
      cfg.extensions;

    programs.helium-browser.finalPackage = configuredPackage;

    home.packages = lib.optional (configuredPackage != null) configuredPackage;

    home.file =
      builtins.listToAttrs (map extensionFile cfg.extensions)
      // builtins.listToAttrs (map dictionaryFile cfg.dictionaries)
      // lib.optionalAttrs (cfg.nativeMessagingHosts != []) {
        "${relativeConfigDirectory}/NativeMessagingHosts" = {
          source = "${nativeMessagingHosts}/etc/chromium/native-messaging-hosts";
          recursive = true;
        };
      };

    home.activation.helium-browser = mkIf (cfg.profiles != {} || localStateSettings != {}) (lib.hm.dag.entryAfter ["writeBoundary"] ''
      if ${pgrep} -u "$(${pkgs.coreutils}/bin/id -u)" -x ${processName} >/dev/null 2>&1; then
        echo "helium-browser: Helium is running; skipping profile reconciliation."
      else
        ${preferencePerl}/bin/perl ${./reconcile-preferences.pl} ${lib.escapeShellArg cfg.configDirectory} ${preferencePlan}
      fi
    '');

    xdg.mimeApps = mkIf cfg.setAsDefaultBrowser {
      enable = true;
      associations.added = mimeAssociations;
      defaultApplications = mimeAssociations;
    };

    home.sessionVariables = mkIf cfg.setAsDefaultBrowser {
      BROWSER = "helium";
    };
  };
}
