{
  lib,
  appimageTools,
  fetchurl,
}:
let
  pname = "reason-desktop";
  version = "0.1.123";
  src = fetchurl {
    name = "Reason-${version}-x86_64.AppImage";
    # The public endpoint serves the current Linux release via a signed URL.
    # Update the version and hash together when Reason publishes a new release.
    url = "https://reason.bot/api/desktop-download?os=linux&arch=x64&package=appimage";
    hash = "sha256-bkKOhi7tLl/yKPczHXtiY6i9+ZP3a8vk/unDP3JayFc=";
  };
  contents = appimageTools.extract { inherit pname version src; };
in
appimageTools.wrapType2 {
  inherit pname version src;

  extraInstallCommands = ''
    install -Dm644 ${contents}/reason-desktop.desktop "$out/share/applications/reason-desktop.desktop"
    substituteInPlace "$out/share/applications/reason-desktop.desktop" \
      --replace-fail 'Exec=AppRun' "Exec=$out/bin/reason-desktop"
    install -Dm644 ${contents}/reason-desktop.png "$out/share/icons/hicolor/512x512/apps/reason-desktop.png"
  '';

  meta = {
    description = "Reason desktop app for running AI sessions";
    homepage = "https://reason.bot";
    license = lib.licenses.unfree;
    mainProgram = "reason-desktop";
    platforms = [ "x86_64-linux" ];
  };
}
