{inputs, ...}: {
  imports = [
    inputs.helium-browser.nixosModules.default
  ];

  programs.helium-browser = {
    enable = true;

    policies = {
      PasswordManagerEnabled = false;
      BrowserSignin = 0;
      URLBlocklist = ["file:///tmp/blocked.html"];
    };
  };
}
