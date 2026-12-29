{
  callPackage,
  installShellFiles,
  lib,
  makeWrapper,
  stdenvNoCC,
}:

let
  # Version and hashes: vakna.toml, updated by the nightly job.
  sources = callPackage ./_sources/vakna/generated.nix { };
  platforms = {
    x86_64-linux = sources.vakna-amd64;
    aarch64-linux = sources.vakna-arm64;
  };
  source =
    platforms.${stdenvNoCC.hostPlatform.system}
      or (throw "vakna: unsupported platform ${stdenvNoCC.hostPlatform.system}");
in
stdenvNoCC.mkDerivation {
  pname = "vakna";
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
    install -Dm755 "$src" "$out/bin/vakna"
    # Nix store binaries are read-only, so disable the built-in daily self-updater by default.
    wrapProgram "$out/bin/vakna" --set-default VAKNA_AUTO_UPDATE off
    installShellCompletion --cmd vakna \
      --bash <("$out/bin/vakna" completion bash) \
      --fish <("$out/bin/vakna" completion fish) \
      --zsh <("$out/bin/vakna" completion zsh)
    runHook postInstall
  '';

  meta = {
    description = "Vakna CLI for creating and managing isolated Linux microVM boxes";
    homepage = "https://vakna.com";
    license = lib.licenses.unfree;
    mainProgram = "vakna";
    platforms = builtins.attrNames platforms;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
