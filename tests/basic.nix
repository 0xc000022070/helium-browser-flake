{...}: {
  homeModule = ../examples/01-basic-home-manager.nix;

  testScript = ''
    assert "Helium" in helium("--version")

    machine.succeed("echo '<p>helium-flake-marker</p>' > /tmp/page.html")
    assert "helium-flake-marker" in helium("--headless --disable-gpu --dump-dom file:///tmp/page.html")
    machine.succeed(f"test -d '{config_dir}/Default'")

    applications = "/etc/profiles/per-user/testuser/share/applications"
    machine.succeed(f"grep -F 'Exec=helium %U' {applications}/helium.desktop")
    machine.succeed(f"grep -F 'Exec=helium --incognito %U' {applications}/helium-private.desktop")
    machine.succeed("test -f /etc/profiles/per-user/testuser/share/icons/hicolor/256x256/apps/helium.png")

    machine.succeed("grep -F 'x-scheme-handler/https=helium.desktop' /home/testuser/.config/mimeapps.list")
    machine.succeed("grep -F 'BROWSER=\"helium\"' /etc/profiles/per-user/testuser/etc/profile.d/hm-session-vars.sh")
  '';
}
