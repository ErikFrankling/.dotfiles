# Factory Desktop (the Droid desktop app), repacked from Factory's official
# Linux .deb. Neither nixpkgs nor llm-agents.nix packages it (llm-agents only
# has the `droid` CLI). The app runs the droid it bundles in resources/bin,
# version-matched to the app, so that one is kept. It is a Bun single-file
# binary, which patchelf breaks, so it gets llm-agents' wrapBuddy (the same
# fix llm-agents uses for its droid); the Electron files get autoPatchelf.
# Its updater finds neither a script nor a .deb install in the store and
# stays off: update by bumping version and hash (LATEST below).
{
  lib,
  stdenv,
  fetchurl,
  dpkg,
  autoPatchelfHook,
  makeWrapper,
  wrapBuddy,
  alsa-lib,
  at-spi2-atk,
  cairo,
  cups,
  dbus,
  expat,
  glib,
  gtk3,
  libdrm,
  libgbm,
  libGL,
  libnotify,
  libsecret,
  libx11,
  libxcb,
  libxcomposite,
  libxdamage,
  libxext,
  libxfixes,
  libxkbcommon,
  libxrandr,
  libxshmfence,
  nspr,
  nss,
  pango,
  systemd,
  wayland,
  ripgrep,
  xdg-utils,
}:

stdenv.mkDerivation rec {
  pname = "factory-desktop";
  # https://downloads.factory.ai/factory-desktop/LATEST
  version = "1.23.0";

  src = fetchurl {
    url = "https://downloads.factory.ai/factory-desktop/releases/${version}/linux/x64/factory-desktop_${version}_amd64.deb";
    sha256 = "03qsnb0ap2i2qbiv4222f9b1xsa8y7x3w0jaj559k21ssrr8dq2r";
  };

  nativeBuildInputs = [
    dpkg
    autoPatchelfHook
    makeWrapper
    wrapBuddy
  ];

  buildInputs = [
    alsa-lib
    at-spi2-atk
    cairo
    cups
    dbus
    expat
    glib
    gtk3
    libdrm
    libgbm
    libnotify
    libsecret
    libx11
    libxcb
    libxcomposite
    libxdamage
    libxext
    libxfixes
    libxkbcommon
    libxrandr
    libxshmfence
    nspr
    nss
    pango
    stdenv.cc.cc.lib
  ];

  # dlopen'ed by Chromium at runtime.
  runtimeDependencies = [
    libGL
    libsecret
    (lib.getLib systemd)
    wayland
  ];

  # Plain `dpkg-deb -x` fails on the setuid chrome-sandbox in the sandbox.
  unpackPhase = "dpkg-deb --fsys-tarfile $src | tar -x --no-same-permissions --no-same-owner";

  # Both hooks would walk the whole output; run each on its own files below.
  dontAutoPatchelf = true;
  dontWrapBuddy = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/bin $out/lib
    cp -a usr/lib/factory-desktop $out/lib/
    cp -a usr/share $out/share
    rm -r $out/share/lintian
    makeWrapper $out/lib/factory-desktop/factory-desktop $out/bin/factory-desktop \
      --prefix PATH : ${
        lib.makeBinPath [
          ripgrep
          xdg-utils
        ]
      } \
      --add-flags "\''${NIXOS_OZONE_WL:+\''${WAYLAND_DISPLAY:+--ozone-platform-hint=auto --enable-features=WaylandWindowDecorations}}"
    runHook postInstall
  '';

  postFixup = ''
    app=$out/lib/factory-desktop
    autoPatchelf --no-recurse -- $app/factory-desktop $app/chrome_crashpad_handler \
      $app/chrome-sandbox $app/*.so* \
      $app/resources/app.asar.unpacked/node_modules/keytar/build/Release/keytar.node
    wrapBuddy --no-recurse -- $app/resources/bin/droid
  '';

  meta = {
    description = "Factory Desktop, the desktop app for the Droid coding agent";
    homepage = "https://factory.ai";
    license = lib.licenses.unfree;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "factory-desktop";
    platforms = [ "x86_64-linux" ];
  };
}
