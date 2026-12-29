# Vercel CLI: nixpkgs removed nodePackages.vercel (2026-03); repack the
# official standalone Linux x64 binary and run it through the host's nix-ld.
# Wrap with --set-default SSL_CERT_FILE because ca-distrust.nix sets
# NODE_OPTIONS=--use-openssl-ca globally and the prebuilt binary's OpenSSL
# looks for /etc/ssl/cert.pem (absent on NixOS) if SSL_CERT_FILE is unset.
{
  callPackage,
  makeWrapper,
  stdenvNoCC,
}:
stdenvNoCC.mkDerivation {
  pname = "vercel-cli";
  # Version and hash: vercel.toml, updated by the nightly job.
  inherit ((callPackage ./_sources/vercel/generated.nix { }).vercel) version src;
  nativeBuildInputs = [ makeWrapper ];
  installPhase = ''
    mkdir -p $out/bin
    install -m755 bin/vercel $out/bin/vercel
    wrapProgram $out/bin/vercel --set-default SSL_CERT_FILE /etc/ssl/certs/ca-bundle.crt
    ln -s vercel $out/bin/vc
  '';
  dontFixup = true;
}
