{
  config,
  pkgs,
  inputs,
  hostName,
  username,
  otherPkgs,
  ...
}:

{
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    ../../modules/nixos
    # ../../modules/nixos/openvpn.nix # archived: home VPN is Tailscale now
    ../../modules/nixos/tailscale.nix
    # Must come after tailscale.nix: it layers a husk-security.dev-only
    # override on top of the '~.' default route Tailscale installs.
    # ../../modules/nixos/husk-dns.nix # retired with Husk
    ../../modules/nixos/laptop.nix
    ./dock-awake.nix
    ../../modules/nixos/auto-update.nix
    ../../modules/nixos/agent-backup.nix # nightly agent sessions -> R2 (restic)
    ../../modules/nixos/desktop.nix
    ../../modules/nixos/1password.nix
    # Same endpoint protection as samsung-ablo (Erik, 2026-11-12). Disk
    # encryption and Secure Boot: disk-encryption-plan.md (in-place LUKS2).
    ../../modules/nixos/screen-lock.nix
    ../../modules/nixos/fingerprint.nix
    ../../modules/nixos/antivirus.nix
    # ../../modules/nixos/keyring.nix -- disabled: the default keyring on disk
    # was Default_Keyring, not login.keyring, so PAM never unlocked it and
    # every Secret Service request prompted for a password nobody knew.
    # Trade-off: Claude Desktop safeStorage falls back to basic_text and
    # signs out on restart. Re-enable (and reset ~/.local/share/keyrings) if
    # that becomes annoying again.
    ../../modules/nixos/game.nix
    inputs.home-manager.nixosModules.default
    ../../modules/nixos/vm-host.nix
    inputs.batmon.nixosModules.default
  ];

  # boot.kernelPackages =
  #   let
  #     version = "6.12.31";
  #     kernel = pkgs.linuxKernel.kernels.linux_6_12.override {
  #       argsOverride = {
  #         inherit version;
  #         src = pkgs.fetchurl {
  #           url = "mirror://kernel/linux/kernel/v6.x/linux-${version}.tar.xz";
  #           hash = "sha256-sExbPl324KpenNHv5Sf6yZ+d05pDuX8Tsi+MqT5SS6c="; # to be filled in
  #         };
  #         modDirVersion = null; # https://github.com/NixOS/nixpkgs/blob/007e91615b8127deb57ba0b08e12542abaea1c3f/pkgs/os-specific/linux/kernel/generic.nix#L44
  #       };
  #     };
  #   in
  #   pkgs.linuxKernel.packagesFor kernel;

  # Daily: pull main and switch to the system the homelab built. Only on
  # mains power and on the home network, so it never spends battery or
  # somebody else's data.
  autoUpdate = {
    enable = true;
    homeNetworkOnly = true;
  };

  sops.defaultSopsFile = ./secrets/secrets.yaml;
  sops.defaultSopsFormat = "yaml";

  sops.secrets.syncthing-cert = { };
  sops.secrets.syncthing-key = { };

  sops.secrets.kth-password = {
    owner = username;
  };

  sops.secrets.openvpn = {
    format = "binary";
    # can be also set per secret
    sopsFile = ./secrets/client.ovpn;
  };

  sops.secrets.openvpn-auth = {
    format = "binary";
    sopsFile = ./secrets/openvpn-auth.txt;
  };

  sops.secrets."wireless.env" = { };

  # OpenCode Go API key (modules/home-manager/ai.nix merges it into opencode auth.json).
  sops.secrets.opencode-go-key.owner = username;

  # Erik's login keys are authorized on every host in modules/nixos/default.nix.
  # The ed25519 key that was here ("erikf@arch-erik-pc") was retired on
  # 2026-12-03: its private half had leaked into an agent transcript.

  # The pc pins only this machine's ed25519 host key (knownHosts.framework in
  # modules/nixos/default.nix), so keep offering it until the framework's
  # mldsa44-ed25519 host key is read and pinned there (it was offline on
  # 2026-12-03). Then drop this line to get the shared post-quantum list.
  services.openssh.settings.HostKeyAlgorithms = "ssh-mldsa44-ed25519,ecdsa-sha2-nistp384,ecdsa-sha2-nistp521,rsa-sha2-512,rsa-sha2-256,ssh-ed25519";

  environment.etc."eduroam/ca.pem".source = ./eduroam-ca.pem;

  networking.networkmanager.ensureProfiles = {
    environmentFiles = [ config.sops.secrets."wireless.env".path ];
    profiles.eduroam = {
      connection = {
        id = "eduroam";
        type = "wifi";
      };
      wifi = {
        mode = "infrastructure";
        ssid = "eduroam";
      };
      wifi-security = {
        key-mgmt = "wpa-eap";
      };
      "802-1x" = {
        eap = "peap";
        identity = "$eduroam_identity";
        password = "$eduroam_psk";
        phase2-auth = "mschapv2";
        anonymous-identity = "$eduroam_identity";
        ca-cert = "/etc/eduroam/ca.pem";
        subject-match = "lan.kth.se";
      };
      ipv4.method = "auto";
      ipv6.method = "auto";
    };
  };

  # The router reserves 192.168.50.133 for the KVM ethernet adapter (r8152,
  # 34:1b:22:83:55:87), so wired links must keep the real MAC. Wi-Fi gets a MAC
  # that is stable per network but differs between networks.
  networking.networkmanager.ethernet.macAddress = "permanent";
  networking.networkmanager.wifi.macAddress = "stable";
  # A hand-placed 2024 file that, despite its name, turned on a random MAC for
  # every connection, which broke the DHCP reservation.
  systemd.tmpfiles.rules = [ "r /etc/NetworkManager/conf.d/90-disable-randomization.conf" ];

  networking.networkmanager.dispatcherScripts = [
    {
      source = pkgs.writeShellScript "framework-disable-wifi-on-ethernet" ''
        set -eu

        interface="''${1:-}"
        action="''${2:-}"
        nmcli="${pkgs.networkmanager}/bin/nmcli"
        logger="${pkgs.util-linux}/bin/logger"

        # NetworkManager triggers this dispatcher for many device types and events.
        # Keep the policy simple for this laptop: if any Ethernet link is connected,
        # Wi-Fi should be disabled so the router only sees the wired MAC.
        case "$action" in
          up|down|dhcp4-change|dhcp6-change|connectivity-change)
            ;;
          *)
            exit 0
            ;;
        esac

        ethernet_connected="$(
          "$nmcli" --terse --fields TYPE,STATE device status \
            | ${pkgs.gnugrep}/bin/grep -q '^ethernet:connected$' && printf yes || printf no
        )"

        wifi_enabled="$("$nmcli" --terse radio wifi)"

        if [ "$ethernet_connected" = "yes" ] && [ "$wifi_enabled" = "enabled" ]; then
          "$logger" -t framework-network "Ethernet is connected on $interface ($action); disabling Wi-Fi"
          "$nmcli" radio wifi off
          exit 0
        fi

        if [ "$ethernet_connected" = "no" ] && [ "$wifi_enabled" = "disabled" ]; then
          "$logger" -t framework-network "No Ethernet links remain after $interface ($action); enabling Wi-Fi"
          "$nmcli" radio wifi on
        fi
      '';
      type = "basic";
    }
  ];

  # virtualisation.vmware.host.enable = true;
  # virtualisation.virtualbox.host.enable = true;
  # virtualisation.virtualbox.host.enableKvm = true;
  # virtualisation.virtualbox.host.addNetworkInterface = false;
  # users.extraGroups.vboxusers.members = [ "${username}" ];

  programs.virt-manager.enable = true;
  users.groups.libvirtd.members = [ "${username}" ];
  virtualisation.libvirtd.enable = true;
  virtualisation.spiceUSBRedirection.enable = true;

  virtualisation.docker.enable = true;
  users.extraUsers."${username}".extraGroups = [ "docker" ];

  virtualisation.podman = {
    enable = true;
    dockerCompat = false;
    defaultNetwork.settings.dns_enabled = true;
  };

  # Open ports in the firewall.
  networking.firewall.allowedTCPPorts = [ 8083 ];
  # networking.firewall.allowedUDPPorts = [ ... ];
  # Or disable the firewall altogether.
  # networking.firewall.enable = false;

  networking.hostName = "framework"; # Define your hostname.

  # Logs and metrics to the homelab (modules/nixos/observability).
  observability = {
    enable = true;
    probes.time-agent = "http://127.0.0.1:5600/health";
  };
  # networking.wireless.enable = true;  # Enables wireless support via wpa_supplicant.

  # Enable fw-fanctrl
  hardware.fw-fanctrl.enable = true;

  # Add a custom config
  hardware.fw-fanctrl.settings = {
    defaultStrategy = "slow";
    strategies = {
      "slow" = {
        fanSpeedUpdateFrequency = 2;
        movingAverageInterval = 100;
        speedCurve = [
          {
            temp = 0;
            speed = 0;
          }
          {
            temp = 50;
            speed = 0;
          }
          {
            temp = 65;
            speed = 0;
          }
          {
            temp = 70;
            speed = 15;
          }
          {
            temp = 75;
            speed = 25;
          }
          {
            temp = 80;
            speed = 30;
          }
          {
            temp = 85;
            speed = 50;
          }
          {
            temp = 90;
            speed = 70;
          }
          {
            temp = 95;
            speed = 100;
          }
        ];
      };
      "very-agile" = {
        fanSpeedUpdateFrequency = 5;
        movingAverageInterval = 30;
        speedCurve = [
          {
            temp = 0;
            speed = 15;
          }
          {
            temp = 50;
            speed = 15;
          }
          {
            temp = 65;
            speed = 35;
          }
          {
            temp = 70;
            speed = 40;
          }
          {
            temp = 75;
            speed = 50;
          }
          {
            temp = 80;
            speed = 80;
          }
          {
            temp = 85;
            speed = 100;
          }
        ];
      };
    };
  };
  # enables updating firmware without booting to bios
  services.fwupd.enable = true;

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  # fix for amdgpu kernel bug https://gitlab.freedesktop.org/drm/amd/-/issues/3388
  boot.kernelParams = [ "amdgpu.dcdebugmask=0x10" ];

  # Configure keymap in X11
  services.xserver = {
    xkb = {
      variant = "";
      layout = "us";
    };
  };

  # Configure console keymap
  # console.keyMap = "sv-latin1";

  home-manager = {
    # also pass inputs to home-manager modules
    extraSpecialArgs = {
      inherit
        inputs
        hostName
        username
        otherPkgs
        ;
    };
    users = {
      "${username}" = import ./home.nix;
    };
  };

  # List packages installed in system profile. To search, run:
  # $ nix search wget
  environment.systemPackages = with pkgs; [
    #  wget
    # swi-prolog-gui
    fw-ectool
    batmon
  ];
}
