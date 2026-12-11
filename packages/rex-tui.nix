{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "rex-tui";
  version = "1.3.1";

  src = fetchurl {
    url = "https://github.com/zzwong/rex-ox/releases/download/v${finalAttrs.version}/rex-ox-${finalAttrs.version}-linux-x86_64.tar.gz";
    hash = "sha256-7M5T1tWkS7bGG2QiSB2sx9SdQvbOp4twHND6wFXaqKU=";
  };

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
})
