{self}: {
  config,
  pkgs,
  lib,
  ...
}: let
  cfg = config.programs.helium-browser;
  jsonFormat = pkgs.formats.json {};
in {
  options.programs.helium-browser = {
    enable = lib.mkEnableOption "Helium Browser";

    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = self.packages.${pkgs.stdenv.hostPlatform.system}.default;
      defaultText = "helium-browser-flake.packages.\${pkgs.system}.default";
      description = "Helium package to install system-wide. Use null when Home Manager installs it.";
    };

    policies = lib.mkOption {
      type = lib.types.attrsOf jsonFormat.type;
      default = {};
      example = {
        PasswordManagerEnabled = false;
        URLBlocklist = ["example.com"];
      };
      description = ''
        Chromium enterprise policies, written to
        /etc/chromium/policies/managed/helium.json. Helium shares that
        directory with Chromium, so both browsers apply them.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = lib.optional (cfg.package != null) cfg.package;

    environment.etc."chromium/policies/managed/helium.json" = lib.mkIf (cfg.policies != {}) {
      source = jsonFormat.generate "helium-policies.json" cfg.policies;
    };
  };
}
