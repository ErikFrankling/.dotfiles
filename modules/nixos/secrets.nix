{
  pkgs,
  inputs,
  username,
  ...
}:

{
  environment.systemPackages = with pkgs; [ sops ];

  imports = [ inputs.sops-nix.nixosModules.sops ];

  # sops.defaultSopsFile = ../../secrets/secrets.yaml;
  # sops.defaultSopsFormat = "yaml";

  # Post-quantum age identity (age1pq, hybrid ML-KEM-768), 2026-12-03; the
  # recipient is &pq in .sops.yaml and every file is encrypted to it alone. A
  # new machine gets a copy of this file (root, 0600) before its first
  # activation; a missing key fails loudly instead of generating a stand-in.
  sops.age.keyFile = "/var/lib/sops-nix/key.txt";
  sops.age.generateKey = false;
  # No SSH-derived (X25519) identity any more.
  sops.age.sshKeyPaths = [ ];

  # sops.secrets.example-key = { };
  # sops.secrets.syncthing.framework.cert = { };
  # sops.secrets.syncthing.framework.key = { };
}
