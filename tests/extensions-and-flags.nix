{...}: {
  homeModule = ../examples/03-extensions-and-flags.nix;

  testScript = ''
    import re

    extension = read_json(f"{config_dir}/External Extensions/ldpochfccmkkmhdbclfhpagapcfdljkj.json")
    assert re.fullmatch(r"https://clients2\.google\.com/service/update2/crx\?prodversion=\d+(\.\d+){3}", extension["external_update_url"]), extension

    wrapper = machine.succeed("cat /etc/profiles/per-user/testuser/bin/helium")
    assert f"--user-data-dir={config_dir}" in wrapper, wrapper
    assert "--no-default-browser-check" in wrapper, wrapper
    assert "TZ" in wrapper, wrapper

    assert "Helium" in helium("--version")
  '';
}
