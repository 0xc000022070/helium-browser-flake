let
  flake = builtins.getFlake (toString ../.);
  pkgs = flake.inputs.nixpkgs.legacyPackages.${builtins.currentSystem};
in
  (flake.inputs.home-manager.lib.homeManagerConfiguration {
    inherit pkgs;
    extraSpecialArgs.inputs.helium-browser = flake;
    modules = [
      ../examples/02-profile-preferences.nix
      ../examples/03-extensions-and-flags.nix
      {
        home = {
          username = builtins.getEnv "USER";
          homeDirectory = builtins.getEnv "HOME";
          stateVersion = "26.05";
        };
      }
    ];
  }).activationPackage
