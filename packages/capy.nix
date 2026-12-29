{
  lib,
  appimageTools,
  callPackage,
}:
let
  # Version and hash: capy.toml, updated by the nightly job.
  inherit ((callPackage ./_sources/capy/generated.nix { }).capy) pname version src;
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
