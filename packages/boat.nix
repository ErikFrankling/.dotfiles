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
      arch = "x64";
      hash = "sha256-tABCKS6k14Ah/IK5XZV1uyWkVcXHSqnArNsRByK+XAo=";
    };
    aarch64-linux = {
      arch = "arm64";
      hash = "sha256-zlDfNEEFrehu63Nsw/95gmDXdIJswebtSuAvxX/r5N8=";
    };
  };
  source =
    sources.${stdenvNoCC.hostPlatform.system}
      or (throw "boat: unsupported platform ${stdenvNoCC.hostPlatform.system}");
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "boat";
  version = "1.0.207";

  # Where https://boat.dev/api/boat/cli/download redirects to.
  src = fetchurl {
    url = "https://github.com/ariana-dot-dev/agent-server/releases/download/boat-cli-v${finalAttrs.version}/boat-linux-${source.arch}";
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
    platforms = builtins.attrNames sources;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
