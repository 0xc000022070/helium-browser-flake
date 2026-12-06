let
  flake = builtins.getFlake (toString ../.);
  pkgs = flake.inputs.nixpkgs.legacyPackages.${builtins.currentSystem};
in {
  python = pkgs.python3.withPackages (ps: [ps.watchdog]);
  activation =
    (flake.inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs.inputs.helium-browser = flake;
      modules = [
        ../examples/02-profile-preferences.nix
        ../examples/03-extensions-and-flags.nix
        ({lib, ...}: {
          # Exercise activation without changing the runner's packages or services.
          systemd.user.enable = false;
          launchd.enable = false;
          home.activation.installPackages = lib.mkForce (lib.hm.dag.entryAfter ["writeBoundary"] "");
          home = {
            username = builtins.getEnv "USER";
            homeDirectory = builtins.getEnv "HOME";
            stateVersion = "26.05";
          };
        })
      ];
    }).activationPackage;
}
