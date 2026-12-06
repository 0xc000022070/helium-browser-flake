{
  variant,
  commandLineArgs ? [],
  environment ? {},
  enablePrivateDesktopEntry ? false,
  lib,
  stdenv,
  fetchurl,
  makeWrapper,
  autoPatchelfHook,
  copyDesktopItems,
  makeDesktopItem,
  wrapGAppsHook3,
  _7zz,
  alsa-lib,
  at-spi2-atk,
  at-spi2-core,
  atk,
  cairo,
  cups,
  dbus,
  expat,
  fontconfig,
  freetype,
  gdk-pixbuf,
  glib,
  gtk3,
  libGL,
  libdrm,
  libgbm,
  libpulseaudio,
  libva,
  libvdpau,
  libx11,
  libxcb,
  libxcomposite,
  libxcursor,
  libxdamage,
  libxext,
  libxfixes,
  libxi,
  libxkbcommon,
  libxrandr,
  libxrender,
  libxscrnsaver,
  libxshmfence,
  libxtst,
  mesa,
  nspr,
  nss,
  pango,
  pciutils,
  pipewire,
  systemd,
  vulkan-loader,
  wayland,
}: let
  runtimeLibraries = [
    alsa-lib
    at-spi2-atk
    at-spi2-core
    atk
    cairo
    cups
    dbus
    expat
    fontconfig
    freetype
    gdk-pixbuf
    glib
    gtk3
    libGL
    libdrm
    libgbm
    libpulseaudio
    libva
    libvdpau
    libx11
    libxcb
    libxcomposite
    libxcursor
    libxdamage
    libxext
    libxfixes
    libxi
    libxkbcommon
    libxrandr
    libxrender
    libxscrnsaver
    libxshmfence
    libxtst
    mesa
    nspr
    nss
    pango
    pipewire
    systemd
    vulkan-loader
    wayland
  ];

  environmentArgs = lib.concatStringsSep " " (
    lib.mapAttrsToList (
      name: value: "--set ${lib.escapeShellArg name} ${lib.escapeShellArg value}"
    )
    environment
  );

  flagArgs =
    lib.concatMapStringsSep " " (
      argument: "--add-flag ${lib.escapeShellArg argument}"
    )
    commandLineArgs;

  desktopItem = makeDesktopItem {
    name = "helium";
    desktopName = "Helium";
    genericName = "Web Browser";
    exec = "helium %U";
    icon = "helium";
    categories = ["Network" "WebBrowser"];
    mimeTypes = [
      "application/pdf"
      "application/xhtml+xml"
      "application/xml"
      "text/html"
      "text/xml"
      "x-scheme-handler/http"
      "x-scheme-handler/https"
    ];
    startupNotify = true;
    terminal = false;
    actions = {
      new-window = {
        name = "New Window";
        exec = "helium";
      };
      new-private-window = {
        name = "New Incognito Window";
        exec = "helium --incognito";
      };
    };
  };

  privateDesktopItem = makeDesktopItem {
    name = "helium-private";
    desktopName = "Helium - Private Session";
    genericName = "Private Web Browser";
    exec = "helium --incognito %U";
    icon = "helium";
    categories = ["Network" "WebBrowser"];
    terminal = false;
  };
in
  stdenv.mkDerivation {
    pname = "helium-bin";
    inherit (variant) version;

    src = fetchurl {
      inherit (variant) url hash;
    };

    nativeBuildInputs =
      [makeWrapper]
      ++ lib.optionals stdenv.hostPlatform.isLinux [
        autoPatchelfHook
        copyDesktopItems
        wrapGAppsHook3
      ]
      ++ lib.optionals stdenv.hostPlatform.isDarwin [_7zz];

    buildInputs = lib.optionals stdenv.hostPlatform.isLinux runtimeLibraries;

    runtimeDependencies = lib.optionals stdenv.hostPlatform.isLinux [
      libGL
      libva
      pciutils
      pipewire
    ];

    autoPatchelfIgnoreMissingDeps = lib.optionals stdenv.hostPlatform.isLinux [
      "libQt5Core.so.5"
      "libQt5Gui.so.5"
      "libQt5Widgets.so.5"
      "libQt6Core.so.6"
      "libQt6Gui.so.6"
      "libQt6Widgets.so.6"
    ];

    # undmg cannot read Helium's APFS image
    unpackPhase = lib.optionalString stdenv.hostPlatform.isDarwin ''
      runHook preUnpack
      7zz x -snld -bso0 -bsp0 "$src" "Helium/Helium.app"
      runHook postUnpack
    '';

    dontWrapGApps = true;

    desktopItems = lib.optionals stdenv.hostPlatform.isLinux (
      [desktopItem] ++ lib.optional enablePrivateDesktopEntry privateDesktopItem
    );

    installPhase =
      if stdenv.hostPlatform.isDarwin
      then ''
        runHook preInstall

        mkdir -p "$out/Applications" "$out/bin"
        cp -R Helium/Helium.app "$out/Applications/Helium.app"

        makeWrapper "$out/Applications/Helium.app/Contents/MacOS/Helium" "$out/bin/helium" \
          ${environmentArgs} \
          ${flagArgs}

        runHook postInstall
      ''
      else ''
        runHook preInstall

        mkdir -p "$out/lib/helium" "$out/bin"
        cp -R . "$out/lib/helium"

        ln -sf "${vulkan-loader}/lib/libvulkan.so.1" "$out/lib/helium/libvulkan.so.1"

        for logo in product_logo_*.png; do
          size="''${logo//[^0-9]/}"
          install -Dm644 "$logo" "$out/share/icons/hicolor/''${size}x''${size}/apps/helium.png"
        done

        runHook postInstall
      '';

    postFixup = lib.optionalString stdenv.hostPlatform.isLinux ''
      makeWrapper "$out/lib/helium/helium" "$out/bin/helium" \
        "''${gappsWrapperArgs[@]}" \
        --set CHROME_VERSION_EXTRA Nix \
        --set CHROME_WRAPPER "$out/bin/helium" \
        --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath runtimeLibraries}" \
        ${environmentArgs} \
        ${flagArgs}
    '';

    dontFixup = stdenv.hostPlatform.isDarwin;

    # Launching the bundle inside the build makes macOS App Management deny
    # the store's later metadata canonicalisation.
    doInstallCheck = stdenv.hostPlatform.isLinux;
    installCheckPhase = ''
      runHook preInstallCheck
      "$out/bin/helium" --version | grep -F "${variant.version}"
      runHook postInstallCheck
    '';

    passthru = {
      inherit commandLineArgs enablePrivateDesktopEntry environment;
      inherit (variant) chromiumVersion;
    };

    meta = {
      description = "Private, fast, and honest Chromium-based web browser";
      homepage = "https://helium.computer/";
      downloadPage = "https://github.com/imputnet/helium-linux/releases";
      license = lib.licenses.gpl3Only;
      mainProgram = "helium";
      mainDarwinApp = "Helium.app";
      platforms = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
      sourceProvenance = [lib.sourceTypes.binaryNativeCode];
    };
  }
