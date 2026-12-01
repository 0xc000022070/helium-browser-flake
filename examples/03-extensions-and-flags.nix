{inputs, ...}: {
  imports = [
    inputs.helium-browser.homeModules.default
  ];

  programs.helium-browser = {
    enable = true;

    extensions = [
      {id = "ldpochfccmkkmhdbclfhpagapcfdljkj";}
      {id = "dffbjiomnajbmlhjelpipfldgkijdemn";}
    ];

    commandLineArgs = [
      "--enable-features=WaylandWindowDecorations,WebRTCPipeWireCapturer"
      "--no-default-browser-check"
    ];

    environment.TZ = "UTC";

    profiles.default.services.enable = false;
  };
}
