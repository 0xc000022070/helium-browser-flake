{
  self,
  pkgs,
  home-manager,
}: let
  home = home-manager.lib.homeManagerConfiguration {
    inherit pkgs;
    extraSpecialArgs.inputs.helium-browser = self;
    modules = [
      ../examples/02-profile-preferences.nix
      ../examples/03-extensions-and-flags.nix
      {
        home = {
          username = "testuser";
          homeDirectory = "/Users/testuser";
          stateVersion = "26.05";
        };
      }
    ];
  };

  cfg = home.config.programs.helium-browser;
  package = cfg.finalPackage;
in {
  home-manager = assert cfg.configDirectory == "/Users/testuser/Library/Application Support/net.imput.helium";
    pkgs.runCommand "helium-browser-darwin" {} ''
      test -e "${package}/Applications/Helium.app/Contents/_CodeSignature/CodeResources"
      grep -F -- "--user-data-dir=${cfg.configDirectory}" "${package}/bin/helium"
      grep -F -- "--no-default-browser-check" "${package}/bin/helium"
      test -e "${home.activationPackage}"

      touch "$out"
    '';
}
