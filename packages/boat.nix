{
  callPackage,
  installShellFiles,
  lib,
  makeWrapper,
  stdenvNoCC,
}:

let
  # Version and hashes: boat.toml, updated by the nightly job.
  sources = callPackage ./_sources/boat/generated.nix { };
  platforms = {
    x86_64-linux = sources.boat-x64;
    aarch64-linux = sources.boat-arm64;
  };
  source =
    platforms.${stdenvNoCC.hostPlatform.system}
      or (throw "boat: unsupported platform ${stdenvNoCC.hostPlatform.system}");
in
stdenvNoCC.mkDerivation {
  pname = "boat";
  inherit (source) version src;

  dontUnpack = true;
  dontBuild = true;
  dontStrip = true;

  nativeBuildInputs = [
    installShellFiles
    makeWrapper
  ];

  installPhase = ''
    runHook preInstall
    install -Dm755 "$src" "$out/bin/boat"
    # Nix store binaries are read-only, so turn off the built-in self-updater.
    wrapProgram "$out/bin/boat" --set-default BOAT_NO_UPDATE 1
    export HOME="$TMPDIR"
    installShellCompletion --cmd boat \
      --bash <("$out/bin/boat" completions bash) \
      --fish <("$out/bin/boat" completions fish) \
      --zsh <("$out/bin/boat" completions zsh)
    runHook postInstall
  '';

  meta = {
    description = "Boat CLI for persistent Linux VM sandboxes for agents";
    homepage = "https://boat.dev";
    license = lib.licenses.unfree;
    mainProgram = "boat";
    platforms = builtins.attrNames platforms;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
