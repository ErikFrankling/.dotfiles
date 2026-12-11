{
  lib,
  appimageTools,
  fetchurl,
}:
let
  pname = "capy";
  version = "0.11.1";
  src = fetchurl {
    url = "https://downloads.capy.ai/stable/capy-${version}-x86_64.AppImage";
    hash = "sha256-ZCsWMBQT5CrMIMOpIx7BmGqYNQRe5cGGpxEOLYnwBA8=";
  };
  contents = appimageTools.extract { inherit pname version src; };
in
appimageTools.wrapType2 {
  inherit pname version src;

  extraInstallCommands = ''
    install -Dm644 ${contents}/capy.desktop "$out/share/applications/capy.desktop"
    substituteInPlace "$out/share/applications/capy.desktop" \
      --replace-fail 'Exec=AppRun' "Exec=$out/bin/capy"
    install -Dm644 ${contents}/capy.png "$out/share/icons/hicolor/512x512/apps/capy.png"
  '';

  meta = {
    description = "Capy desktop app for running coding agents";
    homepage = "https://capy.ai";
    license = lib.licenses.unfree;
    mainProgram = "capy";
    platforms = [ "x86_64-linux" ];
  };
}
