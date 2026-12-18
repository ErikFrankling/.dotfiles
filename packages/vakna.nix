{
  fetchurl,
  installShellFiles,
  lib,
  makeWrapper,
  stdenvNoCC,
}:

let
  sources = {
    x86_64-linux = {
      arch = "amd64";
      hash = "sha256-o++dXBZr2jp56TljNjSR+95IpKThfMyB8b4fulVt95o=";
    };
    aarch64-linux = {
      arch = "arm64";
      hash = "sha256-EoyKgdNCyLyAgnW7+Lx/FkxhnOuJ8Mb/FzUoY3svvd0=";
    };
  };
  source =
    sources.${stdenvNoCC.hostPlatform.system}
      or (throw "vakna: unsupported platform ${stdenvNoCC.hostPlatform.system}");
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "vakna";
  version = "0.0.1-main.20261218163424";

  src = fetchurl {
    url = "https://get.vakna.com/cli/${finalAttrs.version}/vakna-linux-${source.arch}";
    inherit (source) hash;
  };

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
    platforms = builtins.attrNames sources;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
