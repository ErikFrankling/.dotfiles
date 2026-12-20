{
  config,
  pkgs,
  inputs,
  username,
  lib,
  ...
}:

{
  imports = [
    ./main-user.nix
    ./fonts.nix
    ./zig.nix
    # ./yubikey-gpg.nix # old GPG/SSH on the key; replaced by ./yubikey.nix (logins only)
    ./yubikey.nix
    ./qmk.nix
    ./secrets.nix
    ./ca-distrust.nix # roots distrusted before nixpkgs catches up (emSign G3)
    # ./nm.nix
    # ./projects/dtek.nix
    ./syncthing.nix
    ./ibus.nix
    ./krb5.nix
    ./nh.nix
    ./windows-vm
    ./notify # notify-erik: push notifications to Erik's phone
    ./observability # logs and metrics to the homelab (Alloy); enabled per host
  ];

  boot.kernel.sysctl = {
    "fs.inotify.max_user_watches" = 524288;
    "fs.inotify.max_user_instances" = 1024;
    # zram-first tuning (ArchWiki "zram", Pop!_OS defaults). A high swappiness
    # makes the kernel compress idle anonymous memory into zram instead of
    # evicting file pages; with swappiness 10 it evicted program code and
    # re-read it from disk until the desktop froze with RAM and zram full and
    # no OOM kill (pc, 2026-10-23 01:35). page-cluster 0: zram has no seek
    # cost, so no readahead. A larger watermark gap wakes kswapd earlier.
    "vm.swappiness" = 150;
    "vm.page-cluster" = 0;
    "vm.watermark_boost_factor" = 0;
    "vm.watermark_scale_factor" = 125;
    # The kernel default, kept on purpose (2026-11-12): any user, agents
    # included, may profile their own processes in user space, but not the
    # kernel. Kernel addresses in samples and call chains defeat KASLR. Since
    # 6.18.x stable, a sampled call chain that includes kernel frames counts
    # as kernel profiling, so `perf record -g` fails with "Failure to open any
    # events" while `perf stat` and `perf record` without -g work. The agent
    # slice does not block perf (no seccomp, no capability drop); profile with
    # `perf record -g --user-callchains` (or `--call-graph dwarf
    # --user-callchains`). Do not lower this to 1 for that.
    "kernel.perf_event_paranoid" = 2;
  };

  # Compressed swap in RAM, used first: much faster than disk swap.
  zramSwap = {
    enable = true;
    # zstd compresses this machine's memory about 2.7x, so a full 75 % device
    # costs about 28 % of RAM. Disk swap (priority below 5) only takes over
    # when it is full.
    memoryPercent = 75;
    priority = 5;
  };

  # When memory really runs out, kill the right process instead of letting the
  # desktop thrash: below 5 % available RAM. The victim is the highest
  # oom_score, which already favours agents (adj 800) and browser content
  # processes (133-300) over the desktop (0); --prefer and --avoid sharpen
  # that. Notifications go to the desktop.
  # Free swap is no longer a condition (it was "under 60 % free" until
  # 2026-11-14). Swap here never fills: the agents stop at their 12 GB swap
  # cap and Erik's apps sit under memory.min, which cannot be swapped out. On
  # 2026-11-14 the kernel's OOM killer fired at 09:04, 10:47 and 17:53-17:57
  # with 70 of 91 GB swap free, and earlyoom never acted.
  services.earlyoom = {
    enable = true;
    freeMemThreshold = 5;
    freeSwapThreshold = 100;
    enableNotifications = true;
    extraArgs = [
      "--prefer"
      "^(Isolated Web Co|Web Content|WebExtensions|\\.?claude.*|node-MainThread|MainThread|tsc|tsgo|java|nix|qemu-system.*|bun|cc1plus|rustc|ffmpeg|stress-ng.*)$"
      "--avoid"
      # `codex` and `opencode` are T3's shared app servers (`codex
      # app-server`, `opencode serve`), each hosting every thread of its
      # provider: on 2026-12-20 23:11 earlyoom killed the 401 MB codex
      # server on samsung-ablo and four Codex threads died together. Exact
      # names only: their tool processes (shells, MCPs, node_repl,
      # codex-code-mode-host, opencode-pty) stay killable. Claude runs one
      # process per thread, so `claude` stays preferred.
      "^(\\.?Hyprland.*|Xwayland|\\.?kitty.*|pipewire.*|wireplumber|systemd.*|dbus-.*|sshd|greetd|login|swayidle|hypridle|\\.?firefox-wrapp.*|t3code.*|\\.?t3-.*|\\.?codex(-wrapp.*)?|\\.?opencode(-wrapp.*)?|nix-daemon|determinate-nix.*|lag-guard|warp-svc)$"
    ];
  };

  programs.nix-ld.enable = true;
  # Added to nix-ld's base set. These are what the chrome-headless-shell T3
  # Code downloads to ~/.t3/tools needs (html_preview / preview_* tools);
  # `t3 browser setup` would apt-get them, which does nothing on NixOS.
  programs.nix-ld.libraries = with pkgs; [
    glib
    nspr
    nss
    at-spi2-core # libatk, libatk-bridge, libatspi
    dbus
    expat
    libgbm
    libxkbcommon
    libx11
    libxcb
    libxcomposite
    libxdamage
    libxext
    libxfixes
    libxrandr
    udev
    alsa-lib
  ];

  # virtualisation.podman = {
  #   enable = true;
  #   dockerCompat = true;
  # };

  # Fish enables this by default. It make rebuilds slow
  documentation = {
    man.cache.enable = false;
    # dev.enable = true;
    # man.generateCaches = true;
    # nixos.includeAllModules = true;
  };

  # Determinate's NixOS module moves the generated nix.conf to
  # /etc/nix/nix.custom.conf (determinate 3.23), so defining that file here
  # collides ("duplicate entry nix/nix.custom.conf"). eval-cores lives in
  # nix.extraOptions below instead.
  # environment.etc."nix/nix.custom.conf".text = ''
  #   eval-cores = 0
  # '';
  environment.etc."dict.conf".text = "server dict.org";

  nix = {
    # nh clean is better
    # gc = {
    #   automatic = true;
    #   dates = "weekly";
    #   options = "--delete-older-than 10d";
    # };

    extraOptions = ''
      min-free = ${toString (1024 * 1024 * 1024 * 10)} # will run GC if less than 10GB is free
      # ...and stop once 20GB is free. Unset (unlimited), every auto-GC tried
      # to delete all garbage, fresh unrooted build outputs included, under the
      # big GC lock that blocks every build (samsung-ablo, 2026-11-19).
      max-free = ${toString (1024 * 1024 * 1024 * 20)}
      eval-cores = 0
    '';

    # The nightly optimiser replaced files of running programs with hard links
    # to identical copies, so their binary showed as "(deleted)": 1Password
    # quits when its own binary is replaced and refuses to talk to a browser
    # whose binary is (its extension then asks for a separate login). Seen
    # 2026-11-10/11 (1Password quit at 05:09/05:17) and 2026-11-20 (Firefox).
    # Deduplicating when a path is added never touches a running file.
    # optimise.automatic = true;
    # optimise.dates = [ "05:00" ]; # Optional; allows customizing optimisation schedule

    settings = {
      auto-optimise-store = true;
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      download-buffer-size = 524288000;
      substituters = [
        "https://install.determinate.systems"
        "https://cache.numtide.com" # prebuilt llm-agents.nix binaries (codex, etc.) — avoids compiling
        "https://nix-community.cachix.org" # community-built packages
      ];
      trusted-public-keys = [
        "cache.flakehub.com-3:hJuILl5sVK4iKm86JzgdXW12Y2Hwd5G07qKtHTOcDCM="
        "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      ];
    };

    # registry = {
    #   nixpkgs.to = {
    #     type = "path";
    #     path = pkgs.path;
    #     # narHash = pkgs.narHash;
    #     narHash = builtins.readFile (
    #       pkgs.runCommandLocal "get-nixpkgs-hash" {
    #         nativeBuildInputs = [ pkgs.nix ];
    #       } "nix-hash --type sha256 --sri ${pkgs.path} > $out"
    #     );
    #   };
    # };
  };

  # Enable networking
  networking.networkmanager.enable = true;
  # networking.networkmanager.wifi.backend = "iwd";

  # One owner for /etc/resolv.conf. NetworkManager, tailscaled, cloudflare-warp
  # and mullvad all write DNS config, and without a manager they overwrite the
  # file and each other. Daemons that speak D-Bus (tailscaled) then program
  # resolved instead of touching the file at all. Enabled for every host rather
  # than only the Tailscale ones, since the race does not need Tailscale.
  services.resolved = {
    enable = true;
    # cloudflare-warp proves its DNS path by resolving `connectivity-check.warp-svc`
    # before the tunnel is up. resolved refuses those names by default, so the
    # probe fails, warp never reaches Connected, and it cannot install the
    # resolver that would have answered. Without this the client is stuck at
    # "Connectivity check failed due to DNS Lookup Failed" forever.
    # settings.Resolve.ResolveUnicastSingleLabel = true; # retired WARP workaround
  };

  nixpkgs.config.allowBroken = true;
  # List packages installed in system profile. To search, run:
  # $ nix search wget
  environment.systemPackages = with pkgs; [
    wl-clipboard
    wl-clipboard-x11
    # networkmanager-openvpn
    # networkmanagerapplet
    distrobox
    dict
  ];
  main-user.enable = true;
  main-user.userName = "${username}";

  programs.fish.enable = true;

  # nix.settings.max-jobs = 1;
  # nix.settings.cores = 1;

  # Configure network proxy if necessary
  # networking.proxy.default = "http://user:password@proxy:port/";
  # networking.proxy.noProxy = "127.0.0.1,localhost,internal.domain";

  # Set your time zone.
  time.timeZone = "Europe/Stockholm";

  # Select internationalisation properties.
  i18n.defaultLocale = "en_US.UTF-8";

  i18n.extraLocaleSettings = {
    LC_ADDRESS = "sv_SE.UTF-8";
    LC_IDENTIFICATION = "sv_SE.UTF-8";
    LC_MEASUREMENT = "sv_SE.UTF-8";
    # LC_MONETARY = "sv_SE.UTF-8";
    LC_NAME = "sv_SE.UTF-8";
    LC_NUMERIC = "sv_SE.UTF-8";
    LC_PAPER = "sv_SE.UTF-8";
    LC_TELEPHONE = "sv_SE.UTF-8";
    # LC_TIME = "sv_SE.UTF-8";
    LC_TIME = "en_GB.UTF-8";
  };

  security.sudo.wheelNeedsPassword = false;

  # Enable automatic login for the user.
  services.getty.autologinUser = "${username}";

  # Allow unfree packages
  nixpkgs.config.allowUnfree = true;

  # Some programs need SUID wrappers, can be configured further or are
  # started in user sessions.
  # programs.mtr.enable = true;
  # programs.gnupg.agent = {
  #   enable = true;
  #   enableSSHSupport = true;
  # };

  # List services that you want to enable:
  # system.autoUpgrade.enable = true;
  # system.autoUpgrade.allowReboot = true;

  # Enable the OpenSSH daemon.
  services.openssh = {
    enable = true;
    settings.PasswordAuthentication = lib.mkDefault false;
    # Post-quantum key exchange only (Erik, 2026-12-03): hybrid ML-KEM-768 or
    # sntrup761, each with X25519. The nixpkgs default also offers plain
    # curve25519 and DH, which a recorded session could be decrypted from
    # later. Every client of these hosts is OpenSSH >= 9.0 (checked in the sshd
    # logs: only the NixOS machines log in).
    settings.KexAlgorithms = [
      "mlkem768x25519-sha256"
      "sntrup761x25519-sha512"
      "sntrup761x25519-sha512@openssh.com"
    ];
    # Authentication off Ed25519 and 256-bit curves (Valsorda 2026-12: ML-DSA,
    # else P-384 or RSA >= 3072). Applies to host keys offered and to login
    # keys accepted, so the old ed25519 login keys (work laptop, two Termux
    # phones, unused 60 days) no longer get in even if still listed.
    # The framework overrides HostKeyAlgorithms until its post-quantum host
    # key is pinned (hosts/framework/configuration.nix).
    # TRANSITION (2026-12-03): ed25519 stays accepted, and ~/.ssh/authorized_keys
    # is read again, until every device Erik logs in from (phone, laptops) has a
    # P-384 or mldsa44 key. The hard cutover locked him out. Remove ssh-ed25519
    # here and set authorizedKeysInHomedir = false only after that.
    settings.HostKeyAlgorithms = lib.mkDefault "ssh-mldsa44-ed25519,ecdsa-sha2-nistp384,ecdsa-sha2-nistp521,rsa-sha2-512,rsa-sha2-256,ssh-ed25519";
    settings.PubkeyAcceptedAlgorithms = "ssh-mldsa44-ed25519,ecdsa-sha2-nistp384,ecdsa-sha2-nistp521,rsa-sha2-512,rsa-sha2-256,ssh-ed25519";
    authorizedKeysInHomedir = true;
    # The post-quantum mldsa44-ed25519 host key (OpenSSH 10.6), then ECDSA
    # P-384 for clients without it (NSA/Valsorda 2026-12: move auth off
    # 256-bit curves), then the nixpkgs defaults that existing pins and
    # sops-nix (the RSA key as GPG) use.
    hostKeys = [
      {
        type = "mldsa44-ed25519";
        path = "/etc/ssh/ssh_host_mldsa44_ed25519_key";
      }
      {
        type = "ecdsa";
        bits = 384;
        path = "/etc/ssh/ssh_host_ecdsa384_key";
      }
      {
        type = "ed25519";
        path = "/etc/ssh/ssh_host_ed25519_key";
      }
      {
        type = "rsa";
        bits = 4096;
        path = "/etc/ssh/ssh_host_rsa_key";
      }
    ];
  };

  # OpenSSH 10.6 cannot load an mldsa44-ed25519 host key made by the
  # experimental 10.4/10.5 support ("ssh-mldsa44-ed25519@openssh.com"); sshd
  # then skips it and offers no post-quantum host key. Such keys were made on
  # every host in Nov 2026. Replace one once; drop this when no host has one.
  system.activationScripts.sshMldsaHostKey = ''
    key=/etc/ssh/ssh_host_mldsa44_ed25519_key
    if ${pkgs.gnugrep}/bin/grep -qs '^ssh-mldsa44-ed25519@openssh.com ' "$key.pub"; then
      rm -f "$key" "$key.pub"
      ${config.programs.ssh.package}/bin/ssh-keygen -q -t mldsa44-ed25519 -N "" -f "$key"
    fi
  '';

  # Erik's login keys from the pc: post-quantum mldsa44-ed25519 (OpenSSH
  # 10.6), and ECDSA P-384 (~/.ssh/id_ecdsa) for servers and GitHub that
  # cannot verify it. The old ed25519 key was retired on 2026-12-03.
  users.users.${username}.openssh.authorizedKeys.keys = [
    "ecdsa-sha2-nistp384 AAAAE2VjZHNhLXNoYTItbmlzdHAzODQAAAAIbmlzdHAzODQAAABhBFeYJmk9SyKgpHYuThHgU1S/YNlgVbzVEh5Ao5R00oVs6125hvuzuHT4ugJpCqXKWEHcGyx592k2IqZf5K+X0af4ixFdj5FUKtbUB+v+u4tWasRaQ59a7U8OhvIAt21QGg== erikf@pc-p384"
    "ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0LWVkMjU1MTkAAAVA549Cj4OunXxycw2l+zRqIDsj9+X7KbqsvGZTUgw5pDCChWbPFMZeF4TKQXcU7UaYMI/NvecVAxEI5iDzsTdDFlQ26uhqyGSRtjaPnxyHjJQVlLlY3uRg5Wy++kNoNBHlknV+D5RjPKDMNRlhcFX5AeLILMjsRX9/hsQ+lX8+klfqIxwk+g7EWurLdTTteWW3V3wO56dxOC4Kwt5GJtohuAfUmPdIYroSa3mifYDxQLhuT8jsj8iyaiKh6zTkhd9E5fl+n883/CHqW82KZyKkqY02dd74YZgN5XyP/RZ9a9/eidXOxnDEDnlZsG8sVOw8pXrse1Mhn6vnyJzGw34efTNtPL3WCpo7C1Q6o/w2uirpsyACC1ThHz09OteLPqXsnxobXUdfZBGqv2YtodqRXYHIBC3wxlQMpOIt/JBBtqV6TjydtFjfh1uSI2kTbrz+MxzxlT+UMyR7VktNclBMaLVXVYfkn28OfdD8+m21Fr3s2bWHdd74ef2PjF5VotWr/cqhR1rBD7qPSxRBDhLF6Jmr1nTDsh/+ZXUuTh4mPbsxo23EajNbwe5nuJHpTY3MYiqwPObN4ISDPVRXAUuE/PCYdpXmoJfKBzW+cb5abIeOJ1qIbJxY3Dtmxrs3v2AMETNZzsipPe03wLdtxs1jAOPsiRtqE7h795WC53+5/Ud8P/x0oxzsglEAgZLG8hkQTEBiLG5o6lawZe3xbLUye8TNOwvdTk+X7Zb+WZJMbGeSr1hv5t8jx7gbL8MEZCAcgGlP4gwsVh/ysCpcAuz02irGHDCpFpK1S5LjJLh06A2MdZOjrPjL7Dc8PfmTapHNeUVKF4Chgcp2uIGeBQ3u9qcuvwNkXJBwU+6a03gWrnCuV/tnYMnngTGRlRUUN9IcdznTHqay8HqZoUb9yy+an5lOV5EZOhpz/HC8T/E99AcndfqiFDc5MBjiDZLiLtNsemdufnLROTMWUc+wofNHO6Q5h6do6ytU7bqROGxKdUMXbBz52SPhMiGPEDujOUaAZiTtxu+fs+xDbIkeSEBxGN6YmPsd6OtQcq8qfq8wwRnyfCSjUXacLPJ8tboHkp7yIwGqWN/xO2oCsGzgXdkQUnHeII9aqMQEXioJe1HKoRulsip1AdBwusGQr3WtmF1W3w2aTHEJvMlgzhVx5SIXpjRMJWXeV4iAUw2SMWLoNVL8RbpDBGdvn1DBspaKnEVCTp2WLAnoHVJsHUHRXqtUBaM39kDBMBtX8CVEwTr2/AFFQMUAGrO4+svVpHdzOWHWqXf1WrNZbyJ5b9vmoEMghytMia3WGPbv38n9X531by6Nw+hl3cCD0vJmsYiMseRuQjcwi4qFIS4IP7pPTAJHTe2U51W+7e3TyWqe8HuP6H2XOtvID7JBcfIOQBL8EnGpVAa2ioEqqVtuGvpuM6HWHQlr/P7ZGEiAB4s3ULk4wn3MFy0uaA4Hxa2tdm6J48WazwKrjsqeAzeclOuyIUFwOBbhqlyqk2zTKoKaW/IrKdDvdm42Y6kx+95uCfGg2Q+qGs+Wn40oRimGK08AX4pHYWGov9NyhBZvrCoQD8lMdMLfWLiBmzu4zspzFk8ZMwP1QB2yJJq+b6m0SiT9kChKAVTA7Hjr+cMX/s+HSiSeEOP0bOqDa6IWSXeMhWGhG1KL1M5FemfnAhy4P+W8ebvfG1e7l0VDsj7xi3EWIU3qX7ps8RfxbRILQKGu/sGfDduXmoIAdpeRWlz+kopFovntLSn5NaKwKnXqIu0arwaarTsGQGrAmF33ZEtGCv0m2CrL erikf@pc-pq"
  ];

  # Mosh server on every host, so `mosh <host>` works between the machines.
  # Also opens UDP 60000-61000 in the firewall; the client comes from
  # home-manager (modules/home-manager/default.nix).
  programs.mosh.enable = true;

  programs.ssh = {
    extraConfig = "
      Host student-shell
        HostName student-shell.sys.kth.se
        User erikfran
        PreferredAuthentications gssapi-with-mic
        GSSAPIAuthentication yes
        GSSAPIDelegateCredentials yes
        # GSSAPIKeyExchange yes
      # Erik's own servers: post-quantum key exchange only. The pin to plain
      # curve25519-sha256 on pc (2026-07-22, no reason recorded; the OpenVPN
      # era) is gone.
      Host pc framework samsung-ablo proxmox k8s naiaclaw nix-builder
        KexAlgorithms mlkem768x25519-sha256,sntrup761x25519-sha512,sntrup761x25519-sha512@openssh.com
      # The post-quantum login key (mldsa44-ed25519), alone, where it exists:
      # the ssh agent holds both keys and would offer ed25519 first. A machine
      # without the key (the framework until it gets a copy) uses ed25519.
      # proxmox (OpenSSH 10.0) and k8s (9.6) cannot verify mldsa44-ed25519.
      Match originalhost pc,nix-builder exec \"test -e ~/.ssh/id_mldsa44_ed25519\"
        IdentityFile ~/.ssh/id_mldsa44_ed25519
        IdentitiesOnly yes
      # Servers that cannot verify it (proxmox OpenSSH 10.0, k8s 9.6, GitHub):
      # ECDSA P-384 rather than a 256-bit curve.
      Match originalhost proxmox,k8s,naiaclaw,github.com exec \"test -e ~/.ssh/id_ecdsa\"
        IdentityFile ~/.ssh/id_ecdsa
        IdentitiesOnly yes
      # Transition (2026-12-03): the framework (offline when the old ed25519
      # key was retired) authorizes only that key until it activates this
      # config. Remove this block, and ~/.ssh/id_ed25519.old on the pc, once
      # the framework has been rebuilt.
      Match originalhost framework exec \"test -e ~/.ssh/id_ed25519.old\"
        IdentityFile ~/.ssh/id_mldsa44_ed25519
        IdentityFile ~/.ssh/id_ecdsa
        IdentityFile ~/.ssh/id_ed25519.old
      Host pc
        Hostname 192.168.50.232
        User erikf
        HostKeyAlgorithms ^ssh-mldsa44-ed25519
      # Through the Proxmox host, which is on the tailnet: the laptop's LAN
      # address changes with DHCP and it is off the LAN when away, but its
      # tailnet address is fixed and reachable from proxmox either way. The
      # pc cannot route to it directly (not a tailnet node, and WARP owns
      # 100.96.0.0/12). The alias keeps the pinned host key valid.
      Host framework
        Hostname 100.107.78.44
        ProxyJump proxmox
        HostKeyAlias framework
        ConnectTimeout 15
        User erikf
      # Work laptop (hosts/samsung-ablo), same route as the framework.
      Host samsung-ablo
        Hostname 100.76.35.74
        ProxyJump proxmox
        HostKeyAlias samsung-ablo
        ConnectTimeout 15
        User erikf
      Host octopi
        Hostname 192.168.50.162
        User pi
      Host proxmox
        Hostname 192.168.50.10
        User root
        # ECDSA P-384 host key (pinned below) over ed25519.
        HostKeyAlgorithms ^ecdsa-sha2-nistp384
      Host k8s naiaclaw
        Hostname 192.168.50.100
        User ubuntu
        HostKeyAlgorithms ^ecdsa-sha2-nistp384
      # GitHub offers ed25519, ECDSA P-256 and RSA-3072 host keys: only the
      # RSA one (pinned below) is not a 256-bit curve.
      Host github.com
        HostKeyAlgorithms rsa-sha2-512,rsa-sha2-256
    ";
    # GitHub's RSA-3072 host key, SHA256:uNiVztksCsDhcc0u9e8BujQXVUpKZIDTMczCvj3tD2s
    # as published at docs.github.com (githubs-ssh-key-fingerprints), 2026-12-03.
    knownHosts.github-rsa = {
      hostNames = [ "github.com" ];
      publicKey = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQCj7ndNxQowgcQnjshcLrqPEiiphnt+VTTvDP6mHBL9j1aNUkY4Ue1gvwnGLVlOhGeYrnZaMgRK6+PKCUXaDbC7qtbW8gIkhL7aGCsOr/C56SJMy/BCZfxd1nWzAOxSDPgVsmerOBYfNqltV9/hWCqBywINIR+5dIg6JTJ72pcEpEjcYgXkE2YEFXV1JHnsKgbLWNlhScqb2UmyRkQyytRLtL+38TGxkxCflmO+5Z8CSSNY7GidjMIZ7Q4zMjA2n1nGrlTDkzwDCsw+wqFPGQA179cnfGWOWRVruj16z6XyvxvjJwbz0wQZ75XK5tKSb7FNyeIEs4TT4jk+S4dhPeAUC5y+bDYirYgM4GC7uEnztnZyaVWQ7B381AK4Qdrwt51ZqExKbQpTUNn+EjqoTwvqNj4kqx5QUCI0ThS/YkOxJCXmPUWZbhjpCg56i+2aB6CmK2JGhn57K5mj0MNdBXA4/WnwH6XoPWJzK5Nyu2zB3nAZp+S5hpQs+p1vN1/wsjk=";
    };
    # Pinned so unattended sessions (the morning systems check) can connect
    # in BatchMode without a first-contact prompt.
    knownHosts.framework.publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICZdbNRoE0KoFkRepeyTaxn/H0C84wlU/0zKguASTub5";
    # The pc's post-quantum host key (OpenSSH 10.6 mldsa44-ed25519). With
    # HostKeyAlgorithms ^ssh-mldsa44-ed25519 on Host pc, ssh checks this one.
    # ECDSA P-384 host keys (homelab ops/updates/install.sh), preferred by
    # HostKeyAlgorithms on Host proxmox and Host k8s above.
    knownHosts.proxmox-p384 = {
      hostNames = [
        "proxmox"
        "192.168.50.10"
      ];
      publicKey = "ecdsa-sha2-nistp384 AAAAE2VjZHNhLXNoYTItbmlzdHAzODQAAAAIbmlzdHAzODQAAABhBCZCU21d2+W98w6kBC2haM0fXtbpImfbDMDqSoO8nNwRB1ESn1LQ4s96Fc9eenQC2d9bsyrGtuMITZE00zTzOes7/qjWPBENIBL1It8pZmlLlm7XkhbuaH/YVqpIpMgEhA==";
    };
    knownHosts.k8s-p384 = {
      hostNames = [
        "k8s"
        "naiaclaw"
        "192.168.50.100"
      ];
      publicKey = "ecdsa-sha2-nistp384 AAAAE2VjZHNhLXNoYTItbmlzdHAzODQAAAAIbmlzdHAzODQAAABhBFIC7hyMajxEMyTtFE3GiFRxYlIeofdSKXMjEIFxetPComTv8CYxcWVljWb15FwC8pDUNkeBebiE/mIoqFmEhhEmhEz21DGwd4XoW2FcLqDK8n54jQqRYtv03Ty9XCuC3g==";
    };
    knownHosts.pc-pq = {
      hostNames = [
        "pc"
        "192.168.50.232"
      ];
      publicKey = "ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0LWVkMjU1MTkAAAVArHtR9MJ1ZcGhZ9JrtoLH7x5UuKNm/0EtTo6uVX8WqYLQQNlqoNBBu6RJYzfkG1XTV7H8wMzxTV6Jvl8tqN5ZFVhE/H7GKUixHC7SUCjZvuN16xGObakL/wlf/Ls+peLbJFSv+LM8mw3wUjHhAtrAatsiOAnFINcjFnlVqiwJko9h+08pAZDu5jZFuCKsJ/+65yqUCSzJJoMvCnOi0wi9NhOsXExCYu4nY6GEgPjma9VHNJBD9xNFqLJgs6mNA76IaiJfCNnE38K+koujzNQEO5kJNFFbaJLO5RVkENJ4qx/crq4xwcAWTXeohwxupEtArTOuFFgy6jq1qAA2q4hrGqr+pCdcPXgneEBgmY5AeLGV6JxaHuWuT7pxLAMRPvTB215T2YRplbIuL4UxE4dq2grHfdHsHC+e3evWyQzCkZQDYjvNXNbb8SpfWDRBH2A+H+XrZgkHwc0DhLMrRMXKbW/wAah/Y+QQV1hSNnVcYrBpJ5cOlKqlACVZewjMg4vnhkczPmokuuQAy44G346+6kTsiP6KLSXgepivBQGQTYRcDOsggwjo2jAvqzjMGqlSAcWr36VeHATv2BA5/Kyk8k4hnsjaTjvHhoQMUj54vQkMigO9BAgSxU3J04n0xENSWuFyIPGb/KexmNOlN+vjMOvdi/4flkJ7SA8V0/MpFZIWQMrQukh+3urROhoLhdg+ks+8MNrYWqCskFnlRhSa4+G1weyneueD3DIs7J/+ug3cBSsFLRCGcMl5B9fAPxL4O6BKw7sXn9yUTeD6ieXOu3PHn8ZqNnXgo9Bq6Vi3SuF8As1fCYutTC3psWRIyi+iL3ouDsGOJV5XfQo7hPvMGY9nbEvS85qkwXtFuR+qeWOUyEXFBkcFHGjth2L0ENxXICmxhJQFV3H9C30TeHNY1es03cyEDERvn8T2sxp76t2IIVuanrqs7u+5g5/dcpZjPe/63sgEDIDJ72vjHy2Kk0K/Od7xFNMfeQN5hqTv7NEY7rTZhJSRk6hm+uoDxqXCF48o7hifS1S56Wh7XjDK4BwgxUxTEkef+JZKAh2f8g4i1YOcpuuQxzCrjag+E481m+qGt7+iOy6001IerbsCD9PvfeZBbt3h0o0WmZjIpelIcNlGrgI31l/BWRPGak77VQokc0t5beRAK+XlKvTnjqk2477MvWvKFJ9pDz+8FTsxg5c1HcyLM9Ok3DSOWTRA2zelDe/vnbiHWfQK+mW70MOjRCAUrGwNrF5oWGsFX9Z1DpY5PbjMl4VXUBdXUf99WF9dcG4Il4QIoQzUnpul0EV68h+hpvLNwEm08dDCx5AtoyhY0FGZ9XfZhgKrA5nNTFhFUCwDsVY7qcLdYKwaf13bqaW+ZtWm3qGJAyEAZli34pioCzUbZXQEH2gWVZdr76eTKLX+SlX0ib3bLOr3+8IhmGm9QRYOx/LjskMEFZhJHyRdD9h8PE+13/DcOJT2BXutC/W37iTYB3tWkiPiuP9bggVEaJRnKXqLixMwzrJIHGtSYXeg4z98rX00karJv6ctB1L+UTcYbCTwDiV+FkTbo5gtoN0e8GjDk4kCeVwPyYOIIU3V1NQm+WfRfIlUqX9+91ibmnVFJuCQd5INWPpqAgPX6TBjCLl1xgwfpZD6ZiLvC1jKx4aHM5s61SGcWSwC9I3vSFJ/GI6aWjZWYb1TrMGcBOkEjdP9ib7C1h6jAgbAq/yHkfZE+6ULgDEPsbzDy9VaWpaJROrETxY9HuUYSlpkmvMYeU6JdpP2VnBu2sj72PhETyvntvN5puk+";
    };
    # Generated before install and placed by nixos-anywhere (hosts/samsung-ablo/README.md).
    knownHosts.samsung-ablo.publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIP5K5UIC0HoIp+45A4jKL/R6wWNqk0LIW+8ROmo+MBjD";
  };

  # Open ports in the firewall.
  # networking.firewall.allowedTCPPorts = [ 22 ];
  # networking.firewall.allowedUDPPorts = [ ... ];
  # Or disable the firewall altogether.
  # networking.firewall.enable = false;

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "24.11"; # Did you read the comment?
}
