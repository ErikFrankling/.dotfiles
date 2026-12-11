{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  ncurses,
}:

stdenv.mkDerivation {
  pname = "rex";
  version = "1.0.1";

  src = fetchurl {
    url = "https://blob.superlogical.com/download/rex/stable/fd6318a2a8b1aeb29f554dc25d55aaaa8febbdb0/rex-linux-amd64.tar.gz";
    hash = "sha256-XtvQI+g3uIzDdrVHrAyECAkZMLphy5QeW0KdoeIqGaw=";
  };
  sourceRoot = ".";

  nativeBuildInputs = [
    autoPatchelfHook
    ncurses
  ];

  dontBuild = true;
  dontStrip = true;
  # Rex must be patched before running it to extract its built-in terminfo.
  dontAutoPatchelf = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 rex "$out/bin/rex"
    ln -s rex "$out/bin/rex-open"
    autoPatchelf "$out/bin/rex"
    "$out/bin/rex" terminfo show > rex.terminfo
    mkdir -p "$out/share/terminfo"
    tic -x -o "$out/share/terminfo" rex.terminfo
    runHook postInstall
  '';

  meta = {
    description = "Superlogical Rex terminal multiplexer server and CLI";
    homepage = "https://superlogical.com/rex";
    license = lib.licenses.unfree;
    mainProgram = "rex";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
