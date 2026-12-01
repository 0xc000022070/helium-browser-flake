{
  self,
  pkgs,
  home-manager,
}: let
  mkTest = name: suitePath: let
    suite = import suitePath {inherit pkgs;};
  in
    pkgs.testers.runNixOSTest {
      inherit name;

      node.specialArgs.inputs.helium-browser = self;

      nodes.machine = {
        imports = [home-manager.nixosModules.home-manager (suite.machineModule or {})];

        virtualisation.memorySize = 2048;

        users.users.testuser = {
          isNormalUser = true;
          uid = 1000;
        };

        home-manager = {
          useGlobalPkgs = true;
          useUserPackages = true;
          extraSpecialArgs.inputs.helium-browser = self;

          users.testuser = {
            imports = [suite.homeModule];

            home.stateVersion = "26.05";
          };
        };
      };

      testScript = ''
        import json

        config_dir = "/home/testuser/.config/net.imput.helium"

        def read_json(path):
            return json.loads(machine.succeed(f"cat '{path}'"))

        def write_json(path, value):
            machine.succeed(f"cat > '{path}' <<'EOF'\n{json.dumps(value)}\nEOF")

        def helium(args):
            return machine.succeed(f"su - testuser -c 'helium {args}'")

        machine.wait_for_unit("multi-user.target")
        machine.wait_for_unit("home-manager-testuser.service")
        ${suite.testScript}
      '';
    };
in
  pkgs.lib.mapAttrs mkTest {
    basic = ./basic.nix;
    preferences = ./preferences.nix;
    extensions-and-flags = ./extensions-and-flags.nix;
    policies = ./policies.nix;
  }
