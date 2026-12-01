{inputs, ...}: {
  imports = [
    inputs.helium-browser.homeModules.default
  ];

  programs.helium-browser = {
    enable = true;
    crashReporting = "disabled";

    profiles.default = {
      appearance = {
        layout = "vertical";
        verticalTabsRight = true;
        centeredLocationBar = true;
      };

      toolbar = {
        showAvatarButton = false;
        showMediaButton = false;
      };

      behavior.newTabNextToActive = true;

      privacy = {
        noise = true;
        globalPrivacyControl = true;
      };

      services.browserUpdates = false;

      settings.browser.show_home_button = false;
    };
  };
}
