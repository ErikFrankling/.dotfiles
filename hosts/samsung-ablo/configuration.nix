# samsung-ablo: Erik's work laptop (Samsung Galaxy Book6 Pro 14, Intel Core Ultra 7
# 356H "Panther Lake"). Set up like the framework, plus the SOC 2 controls in
# soc2.nix. Install and first-boot steps: README.md in this folder.
{
  config,
  pkgs,
  lib,
  inputs,
  hostName,
  username,
  otherPkgs,
  ...
}:

{
  imports = [
    ./hardware-configuration.nix
    # Dual boot instead (Erik, 2026-11-09: keep Windows, ~200 GB, for testing
    # Windows apps). The LUKS partition and file systems are in
    # hardware-configuration.nix; README.md has the partitioning commands.
    # inputs.disko.nixosModules.disko
    # ./disko.nix # whole-disk layout that would wipe Windows
    ./soc2.nix
    ./camera.nix
    ./executor.nix
    ./shim.nix # factory-trusted boot chain, staged without changing BootOrder
    ../../modules/nixos
    ../../modules/nixos/secure-boot.nix
    ../../modules/nixos/tailscale.nix
    ./tailnets.nix # Ablo tailnet on the host, home tailnet in a namespace
    ../../modules/nixos/laptop.nix
    ../../modules/nixos/auto-update.nix
    ../../modules/nixos/desktop.nix
    # ../../modules/nixos/game.nix # work laptop: no Steam
    inputs.home-manager.nixosModules.default
    ../../modules/nixos/vm-host.nix
    inputs.batmon.nixosModules.default
  ];

  networking.hostName = "samsung-ablo";

  # T3 Code for the phone is served over the Ablo tailnet (phone-only): tailnets.nix.
  # Until 2026-11-12 the laptop was in the home tailnet only:
  # systemd.services.t3code-tailnet = {
  #   description = "T3 Code access over Tailscale";
  #   wantedBy = [ "multi-user.target" ];
  #   after = [ "tailscaled.service" "tailscaled-autoconnect.service" ];
  #   requires = [ "tailscaled.service" ];
  #   serviceConfig = {
  #     ExecStart = "${config.services.tailscale.package}/bin/tailscale serve --tcp=3773 tcp://127.0.0.1:3773";
  #     Restart = "on-failure";
  #     RestartSec = 5;
  #   };
  # };

  # Panther Lake (Xe3 graphics, BE211 Wi-Fi, SoundWire audio) wants a new
  # kernel; the LTS one is too old for parts of it.
  boot.kernelPackages = pkgs.linuxPackages_latest;

  # Secure Boot through lanzaboote (modules/nixos/secure-boot.nix); keys are
  # in /var/lib/sbctl, enrolled after install (README.md).
  # /boot is Windows' 800 MB EFI partition, shared; the boot menu lists
  # Windows too. Each generation is a ~70 MB signed image, so keep few.
  boot.lanzaboote.configurationLimit = 5;
  boot.loader.efi.canTouchEfiVariables = true;

  hardware.graphics.extraPackages = with pkgs; [
    intel-media-driver
    vpl-gpu-rt
  ];
  services.fwupd.enable = true;

  # Work laptop: receive cached updates away from home too (on mains power).
  autoUpdate = {
    enable = true;
    homeNetworkOnly = false;
    # Erik, 2026-11-11: kernel updates take effect by themselves. The disk
    # unlocks through the TPM and Hyprland starts locked (modules/nixos/screen-lock.nix).
    rebootForKernel = true;
  };

  # nix-daemon held ~3 GB while auto-update substituted on 2026-12-20 06:01,
  # on a laptop with ~17 GB for everything: up to 16 parallel downloads, each
  # with a 500 MB buffer (modules/nixos/default.nix). Nix's default buffer
  # (64 MiB) and 4 jobs keep the worst case near 256 MB; the cache is on the
  # LAN or tailnet, so fewer jobs cost little.
  nix.settings = {
    download-buffer-size = lib.mkForce (64 * 1024 * 1024);
    max-substitution-jobs = 4;
  };

  # Every whole-system evaluation here (rebuild, nh, nix build/eval of
  # nixosConfigurations or homeConfigurations, from anyone) goes through the
  # pc's eval guard: one at a time, only with 6 GiB available, capped at 8G
  # and at oom_score_adj 1000. On 2026-12-20 23:02 an agent's `rebuild` ran
  # one uncapped at the agents' adj 300. auto-update calls the real nix and
  # guards itself (modules/nixos/auto-update.nix).
  environment.systemPackages = with pkgs; [
    batmon
    (import ../../modules/nixos/agent-priority/eval-guard.nix {
      inherit pkgs lib;
      nix = config.nix.package;
      guardAll = true;
      minAvailMB = 6144;
      capMemory = "8G";
      giveUpHint = "under 6 GiB available for 20 minutes; not evaluating the system now. Try again when memory is free (free -g).";
    })
  ];

  sops.defaultSopsFile = ./secrets/secrets.yaml;
  sops.defaultSopsFormat = "yaml";

  sops.secrets.syncthing-cert = { };
  sops.secrets.syncthing-key = { };
  # OpenCode Go API key (modules/home-manager/ai.nix merges it into opencode auth.json).
  sops.secrets.opencode-go-key.owner = username;

  # No remote access into the work laptop (Erik, 2026-11-11): Ablo's
  # Information Security Policy allows only company-provided remote access
  # tools. The pc used to reach it over SSH (install, agents, a T3 tunnel).
  services.openssh.enable = lib.mkForce false;
  programs.mosh.enable = lib.mkForce false;
  # users.users."${username}".openssh.authorizedKeys.keys = [
  #   "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJXhLc3vVBQPQLGlf4kMJ/WHXPlsXWzuustUwzFj/AaX erikf@arch-erik-pc"
  # ];

  # Same as the framework: keep the real MAC on wired links, a stable
  # per-network one on Wi-Fi.
  networking.networkmanager.ethernet.macAddress = "permanent";
  networking.networkmanager.wifi.macAddress = "stable";

  programs.virt-manager.enable = true;
  users.groups.libvirtd.members = [ "${username}" ];
  virtualisation.libvirtd.enable = true;
  virtualisation.spiceUSBRedirection.enable = true;

  virtualisation.docker.enable = true;
  # BuildKit's cache had no limit here: on 2026-11-19 it held 98.5G (859
  # records, all used within 48 h) and / reached 100%, so Nix's min-free GC
  # spun and every build stalled. 40G keeps a warm cache; BuildKit evicts the
  # least recently used records above it (docs.docker.com/build/cache/garbage-collection).
  virtualisation.docker.daemon.settings.builder.gc = {
    enabled = true;
    defaultKeepStorage = "40GB";
  };
  # Images and stopped containers had no limit either (14G of old images on
  # 2026-12-14). Weekly, drop what nothing used for a week. Volumes stay out:
  # on 2026-12-14 named cargo `target` volumes of agent builds held 123G and
  # filled / (removed by hand), but `allVolumes` would also delete a detached
  # database volume, so they are left to the housekeeping skill.
  virtualisation.docker.autoPrune = {
    enable = true;
    flags = [
      "--all"
      "--filter=until=168h"
    ];
  };
  users.extraUsers."${username}".extraGroups = [ "docker" ];

  # Agent scratch in /tmp (on disk here) ages out after 1 idle day, checked
  # hourly, as on the pc (modules/nixos/agent-priority, not enabled here).
  # systemd's default of 10 days let /tmp reach 100G on 2026-11-19.
  systemd.tmpfiles.rules = [ "q /tmp 1777 root root 1d" ];
  systemd.timers.systemd-tmpfiles-clean.timerConfig.OnUnitActiveSec = lib.mkForce "1h";

  virtualisation.podman = {
    enable = true;
    dockerCompat = false;
    defaultNetwork.settings.dns_enabled = true;
  };

  # Logs and metrics to the homelab (modules/nixos/observability).
  observability = {
    enable = true;
    probes.time-agent = "http://127.0.0.1:5600/health";
  };

  services.xserver.xkb = {
    variant = "";
    layout = "us";
  };

  home-manager = {
    extraSpecialArgs = {
      inherit
        inputs
        hostName
        username
        otherPkgs
        ;
    };
    users."${username}" = import ./home.nix;
  };

  # Installed fresh in November 2026 (the shared default is the pc's 24.11).
  system.stateVersion = lib.mkForce "26.05";
}
