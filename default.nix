{
  pkgs ? import <nixpkgs> {},
  system ? pkgs.stdenv.hostPlatform.system,
}: let
  sources = builtins.fromJSON (builtins.readFile ./sources.json);
  variant = sources.${system} or (throw "Helium Browser does not support ${system}");
in rec {
  helium-unwrapped = pkgs.callPackage ./package.nix {
    inherit variant;
  };

  helium = helium-unwrapped;
  default = helium;
}
