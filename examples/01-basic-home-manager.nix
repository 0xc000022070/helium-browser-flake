{inputs, ...}: {
  imports = [
    inputs.helium-browser.homeModules.default
  ];

  programs.helium-browser = {
    enable = true;
    setAsDefaultBrowser = true;
    enablePrivateDesktopEntry = true;
  };
}
