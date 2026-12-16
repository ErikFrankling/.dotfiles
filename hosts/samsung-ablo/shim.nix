# Factory-trusted shim -> MOK-signed systemd-boot -> Lanzaboote.
# Validated with this laptop's db/dbx in OVMF; see secure-boot-shim.md.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  # Koji removed the original RPM. Reuse the exact signed EFI files from the
  # previously built package, verified by the hash of its uncompressed NAR.
  signedShim =
    pkgs.runCommand "samsung-signed-shim-16.1-10"
      {
        # The cache's copy of this NAR was garbage-collected (404 on 2026-12-16),
        # so it is committed next to this file (1.9 MB, same sha256 as before).
        # src = pkgs.fetchurl {
        #   name = "samsung-signed-shim-16.1-10.nar";
        #   url = "https://nix-cache.erikfrankling.duckdns.org/nar/0i1qmplq8br3sqms7s13asdhrf50bpgc8ypxnyz85dl88y12bizk.nar?hash=izplfpgamrabgf4iwq7xsg87gilrvzj8";
        #   hash = "sha256-88clgkeItoK+t/16xN5doLgMm1Yj6KMr1iMvhOmtOEQ=";
        # };
        src = ./samsung-signed-shim-16.1-10.nar;
        nativeBuildInputs = [ pkgs.nix ];
      }
      ''
        nix-store --restore "$out" < "$src"
      '';
  esp = config.boot.loader.efi.efiSysMountPoint;
  cert = toString config.boot.lanzaboote.publicKeyFile;
in
{
  environment.systemPackages = [
    pkgs.mokutil
    pkgs.efibootmgr
  ];

  # Lanzaboote 1.1 has no shim staging hook. Keep its installer unchanged,
  # then refresh the copy shim loads on EVERY rebuild boot/switch. A static
  # copy would silently leave an old systemd-boot behind after updates.
  system.build.installBootLoader = lib.mkForce (
    pkgs.writeShellScript "install-with-shim" ''
      set -euo pipefail
      export PATH=${
        lib.makeBinPath [
          pkgs.coreutils
          pkgs.gnutar
          pkgs.gnugrep
          pkgs.efibootmgr
          pkgs.openssl
          pkgs.sbsigntool
        ]
      }:$PATH
      backup=/var/lib/sbctl/pre-shim-backup
      if [ ! -e "$backup/esp.tar" ]; then
        install -d -m 0700 "$backup"
        efibootmgr -v > "$backup/boot-entries.txt"
        tar -C ${lib.escapeShellArg esp} -cf "$backup/esp.tar.new" .
        mv "$backup/esp.tar.new" "$backup/esp.tar"
      fi

      ${config.boot.loader.external.installHook} "$@"

      dest=${lib.escapeShellArg "${esp}/EFI/nixos-shim"}
      loader=${lib.escapeShellArg "${esp}/EFI/systemd/systemd-bootx64.efi"}
      sbverify --cert ${lib.escapeShellArg cert} "$loader"
      mkdir -p "$dest"
      # Only our separate directory is changed: no replacement of BOOT,
      # Microsoft or systemd paths, and no key enrollment or BootNext here.
      install -m 0644 ${signedShim}/shimx64.efi "$dest/shimx64.efi.new"
      install -m 0644 ${signedShim}/mmx64.efi "$dest/mmx64.efi.new"
      install -m 0644 "$loader" "$dest/grubx64.efi.new"
      openssl x509 -in ${lib.escapeShellArg cert} -outform DER -out "$dest/db.cer.new"
      for name in shimx64.efi mmx64.efi grubx64.efi db.cer; do
        mv "$dest/$name.new" "$dest/$name"
      done
      if ! efibootmgr -v | grep -Fqi '\EFI\nixos-shim\shimx64.efi'; then
        # --create-only registers a selectable entry without changing BootOrder.
        efibootmgr --create-only --disk /dev/nvme0n1 --part 1 \
          --label 'NixOS (shim)' --loader '\EFI\nixos-shim\shimx64.efi'
      fi
    ''
  );
}
