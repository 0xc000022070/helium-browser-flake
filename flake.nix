{
  description = "Declarative Nix packaging and Home Manager module for Helium Browser";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = {
    self,
    nixpkgs,
    home-manager,
  }: let
    supportedSystems = [
      "x86_64-linux"
      "aarch64-linux"
      "aarch64-darwin"
    ];

    forAllSystems = f:
      nixpkgs.lib.genAttrs supportedSystems (
        system: f nixpkgs.legacyPackages.${system}
      );
  in {
    packages = forAllSystems (pkgs: import ./default.nix {inherit pkgs;});

    apps = forAllSystems (pkgs: {
      default = {
        type = "app";
        program = "${self.packages.${pkgs.stdenv.hostPlatform.system}.default}/bin/helium";
        meta.description = "Privacy-focused Chromium browser";
      };
    });

    overlays.default = final: _: {
      helium = self.packages.${final.stdenv.hostPlatform.system}.default;
    };

    homeModules.default = {
      key = "helium-browser-flake#homeModules.default";
      imports = [(import ./hm-module {inherit self;})];
    };

    nixosModules.default = {
      key = "helium-browser-flake#nixosModules.default";
      imports = [(import ./nixos-module {inherit self;})];
    };

    checks = forAllSystems (pkgs:
      {
        package = self.packages.${pkgs.stdenv.hostPlatform.system}.default;
        preference-seeding = import ./tests/preference-seeding.nix {
          inherit self pkgs home-manager;
        };
      }
      // import (
        if pkgs.stdenv.hostPlatform.isLinux
        then ./tests
        else ./tests/darwin.nix
      ) {
        inherit home-manager pkgs self;
      });

    formatter = forAllSystems (pkgs: pkgs.alejandra);
  };
}
