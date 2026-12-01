{...}: {
  homeModule = {};
  machineModule = ../examples/04-nixos-policies.nix;

  testScript = ''
    policies = read_json("/etc/chromium/policies/managed/helium.json")
    assert policies["PasswordManagerEnabled"] is False, policies

    for page in ["allowed", "blocked"]:
        machine.succeed(f"echo '<p>helium-flake-{page}</p>' > /tmp/{page}.html")

    def dump(page):
        return machine.succeed(
            f"su - testuser -c 'helium --headless --disable-gpu --dump-dom file:///tmp/{page}.html'"
        )

    assert "helium-flake-allowed" in dump("allowed")
    assert "helium-flake-blocked" not in dump("blocked")
  '';
}
