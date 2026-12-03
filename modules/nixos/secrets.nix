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
  # recipient is &pq in .sops.yaml. A new machine gets a copy of this file
  # (root, 0600). Until then sops-nix generates a stand-in key here (a missing
  # key file fails every secret, also the ones still on the legacy key);
  # replace it with the real one.
  sops.age.keyFile = "/var/lib/sops-nix/key.txt";
  sops.age.generateKey = true;
  # Legacy X25519 identity (the SSH key as age). Only files still encrypted
  # to &primary need it; drop it once every file is on &pq. On the pc that
  # key is kept only as id_ed25519.legacy-sops (it stopped being an SSH login
  # key on 2026-12-03); sops-nix skips a path that does not exist.
  sops.age.sshKeyPaths = [
    "/home/${username}/.ssh/id_ed25519.legacy-sops"
    "/home/${username}/.ssh/id_ed25519"
  ];

  # sops.secrets.example-key = { };
  # sops.secrets.syncthing.framework.cert = { };
  # sops.secrets.syncthing.framework.key = { };
}
