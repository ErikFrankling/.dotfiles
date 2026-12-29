{
  lib,
  appimageTools,
  callPackage,
}:
let
  # Version and hash: reason-desktop.toml, updated by the nightly job.
  inherit ((callPackage ./_sources/reason-desktop/generated.nix { }).reason-desktop)
    pname
    version
    src
    ;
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
