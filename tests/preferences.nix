{...}: let
  ownedName = builtins.hashString "sha256" "default";
in {
  homeModule = ../examples/02-profile-preferences.nix;

  testScript = ''
    preferences = f"{config_dir}/Default/Preferences"
    owned = f"{config_dir}/.helium-browser-flake/${ownedName}.json"

    def check_declared(prefs):
        assert prefs["helium"]["browser"]["layout"] == 2, prefs
        assert prefs["helium"]["browser"]["vertical_right_aligned"] is True, prefs
        assert prefs["helium"]["browser"]["show_avatar_button"] is False, prefs
        assert prefs["helium"]["noise"]["enabled"] is True, prefs
        assert prefs["helium"]["services"]["browser_updates"] is False, prefs
        assert prefs["browser"]["show_home_button"] is False, prefs

    check_declared(read_json(preferences))
    assert read_json(f"{config_dir}/Local State")["helium"]["crash_reporting"]["mode"] == -1

    # A leaf an earlier generation declared and this one dropped, next to a
    # value the user changed from the browser.
    prefs = read_json(preferences)
    prefs["helium"]["browser"]["zen_mode"] = True
    prefs["helium"]["browser"]["layout"] = 0
    prefs["user_owned"] = {"kept": 1}
    write_json(preferences, prefs)

    # Simulate an ownership record written before profile modes were added.
    previous = read_json(owned)[2]
    previous["helium"]["browser"]["zen_mode"] = True
    write_json(owned, previous)

    machine.succeed("systemctl restart home-manager-testuser.service")

    prefs = read_json(preferences)
    check_declared(prefs)
    assert "zen_mode" not in prefs["helium"]["browser"], prefs
    assert prefs["user_owned"] == {"kept": 1}, prefs
    assert "zen_mode" not in read_json(owned)[2]["helium"]["browser"]

    helium("--headless --disable-gpu --dump-dom about:blank")

    prefs = read_json(preferences)
    check_declared(prefs)
    assert prefs["user_owned"] == {"kept": 1}, prefs
  '';
}
