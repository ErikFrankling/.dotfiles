{
  lib,
  stdenv,
  callPackage,
  autoPatchelfHook,
}:

stdenv.mkDerivation {
  # Version and hash: rex-tui.toml, updated by the nightly job.
  inherit ((callPackage ./_sources/rex-tui/generated.nix { }).rex-tui) pname version src;

  nativeBuildInputs = [ autoPatchelfHook ];
  buildInputs = [ stdenv.cc.cc.lib ];
  dontBuild = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 bin/rex-tui "$out/bin/rex-tui"
    install -Dm644 share/doc/rex-ox/THIRD-PARTY-NOTICES.txt -t "$out/share/doc/rex-tui"
    runHook postInstall
  '';

  meta = {
    description = "Community terminal client for the Superlogical Rex multiplexer";
    homepage = "https://github.com/zzwong/rex-ox";
    license = lib.licenses.mit;
    mainProgram = "rex-tui";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
