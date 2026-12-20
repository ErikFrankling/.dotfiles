# The `nix` shim of agent-nix.sh as a package. The pc (./default.nix) guards
# only agents' system evaluations; samsung-ablo guards everyone's and caps
# them (hosts/samsung-ablo/configuration.nix).
{
  pkgs,
  lib,
  nix,
  guardAll ? false,
  minAvailMB ? 5120,
  capMemory ? "",
  giveUpHint ? "the pc stayed short of memory for 20 minutes; evaluate on the homelab instead: nix-remote build ... or rebuild --remote",
}:
lib.hiPrio (
  pkgs.writeShellScriptBin "nix" (
    builtins.replaceStrings
      [
        "@realNix@"
        "@flock@"
        "@guardAll@"
        "@minAvailMB@"
        "@capMemory@"
        "@systemdRun@"
        "@giveUpHint@"
      ]
      [
        "${nix}/bin/nix"
        "${pkgs.util-linux}/bin/flock"
        (if guardAll then "1" else "")
        (toString minAvailMB)
        capMemory
        "${pkgs.systemd}/bin/systemd-run"
        giveUpHint
      ]
      (builtins.readFile ./agent-nix.sh)
  )
)
