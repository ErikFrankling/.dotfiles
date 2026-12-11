{
  fetchurl,
  installShellFiles,
  lib,
  stdenvNoCC,
}:

# Use OpenAI's release bundle while the cached llm-agents package catches up.
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "codex";
  version = "0.177.1";

  src = fetchurl {
    url = "https://github.com/openai/codex/releases/download/rust-v${finalAttrs.version}/codex-package-x86_64-unknown-linux-musl.tar.gz";
    hash = "sha256-rd3aVOSGpB44twB3HUuw2hodUcx3orV9vQ6/sI8Gq/M=";
  };

  sourceRoot = ".";
  nativeBuildInputs = [ installShellFiles ];
  dontBuild = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    mkdir -p "$out"
    cp -a bin codex-package.json codex-path codex-resources "$out/"
    installShellCompletion --cmd codex \
      --bash <("$out/bin/codex" completion bash) \
      --fish <("$out/bin/codex" completion fish) \
      --zsh <("$out/bin/codex" completion zsh)
    runHook postInstall
  '';

  meta = {
    description = "OpenAI Codex CLI";
    homepage = "https://github.com/openai/codex";
    license = lib.licenses.asl20;
    mainProgram = "codex";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
