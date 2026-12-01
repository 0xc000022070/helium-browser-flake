{...}: {
  homeModule = ../examples/03-extensions-and-flags.nix;

  testScript = ''
    extension = read_json(f"{config_dir}/External Extensions/ldpochfccmkkmhdbclfhpagapcfdljkj.json")
    assert extension == {"external_update_url": "https://update-url-to-be-replaced.qjz9zk"}, extension

    wrapper = machine.succeed("cat /etc/profiles/per-user/testuser/bin/helium")
    assert f"--user-data-dir={config_dir}" in wrapper, wrapper
    assert "--no-default-browser-check" in wrapper, wrapper
    assert "TZ" in wrapper, wrapper

    assert "Helium" in helium("--version")
  '';
}
