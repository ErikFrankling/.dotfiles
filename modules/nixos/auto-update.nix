# Daily system updates that never compile on this machine.
#
# The homelab builds both hosts' system closures every night and serves them
# as a binary cache (homelab repo: docs/nix-builder.md). The nightly job only
# pushes to main once both closures are built, so main is the state: whatever
# is on main is in the cache. Once a day this module pulls main and rebuilds
# with building forbidden (--max-jobs 0). Anything that would have to compile
# leaves the known-good system running and retries without notifying Erik.
#
# Local work in ~/.dotfiles, committed or not, is handed to a headless Claude
# session first, which commits it, merges main and pushes (the dotfiles-sync
# skill). That checkout is then ahead of what the homelab built, so the
# rebuild is skipped for the day and tomorrow's build picks the changes up.
#
# It does not reboot unless autoUpdate.rebootForKernel is set (the work
# laptop): then a new kernel or initrd schedules a restart five minutes later,
# with a desktop notification; `sudo shutdown -c` cancels it. Otherwise it
# leaves a journal record saying the new kernel is not running yet.
#
# The nightly job that updates flake.lock and drives the build is PC-only and
# lives in ../home-manager/auto-update.
{
  config,
  pkgs,
  lib,
  hostName,
  username,
  ...
}:
let
  cfg = config.autoUpdate;
  cacheUrl = "https://nix-cache.erikfrankling.duckdns.org";
  cacheKey = "nix-cache.erikfrankling.duckdns.org-1:i1VytpUS/NiHyPJq8tWmvhrhfBL7L3+ZOcVYq2BXWdA=";
  home = "/home/${username}";
  dotfiles = "${home}/.dotfiles";

  updateScript = pkgs.writeShellApplication {
    name = "auto-update";
    runtimeInputs = [
      config.nix.package
      pkgs.curl
      pkgs.iproute2
      pkgs.networkmanager
      pkgs.git
      pkgs.openssh
      pkgs.libnotify
      pkgs.coreutils
      pkgs.gnugrep
    ];
    text = ''
      # sudo is a setuid wrapper, and claude lives in the user profile.
      export PATH="/run/wrappers/bin:$PATH:${home}/.nix-profile/bin:/etc/profiles/per-user/${username}/bin:/run/current-system/sw/bin"
      export GIT_SSH_COMMAND="ssh -o BatchMode=yes"

      log="''${XDG_STATE_HOME:-${home}/.local/state}/auto-update"
      mkdir -p "$log"

      notify() {
        echo "$2"
        # Repair automation consumes the journal; routine updates never page Erik.
      }

      ${lib.optionalString cfg.homeNetworkOnly ''
        # Only on the home LAN itself. Through the tailnet the cache is still
        # reachable, but then the download is paid for by whatever network
        # the laptop happens to be on.
        if ! ip -4 -o addr show scope global | grep -v tailscale | grep -q ' ${lib.escapeRegex cfg.homeNetworkPrefix}'; then
          echo "not on the home network; skipping"
          exit 0
        fi
        if nmcli -t -f GENERAL.METERED device show 2> /dev/null | grep -q ':yes'; then
          echo "connection is metered; skipping"
          exit 0
        fi
      ''}
      if ! curl -fsS --max-time 15 -o /dev/null "${cacheUrl}/nix-cache-info"; then
        echo "cache unreachable; skipping"
        exit 0
      fi

      cd ${dotfiles}

      in_sync() {
        git fetch --quiet origin main \
          && [ -z "$(git status --porcelain --untracked-files=no)" ] \
          && [ "$(git branch --show-current)" = main ] \
          && [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ]
      }

      if ! git fetch --quiet origin main; then
        notify normal "Could not reach GitHub to pull the dotfiles. Nothing was changed."
        exit 1
      fi
      pushed_local_work=false
      if [ -z "$(git status --porcelain --untracked-files=no)" ] && [ "$(git branch --show-current)" = main ] \
        && git merge-base --is-ancestor HEAD origin/main; then
        git merge --quiet --ff-only origin/main
      else
        # Uncommitted work, or commits main does not have.
        echo "local dotfiles work found; starting a Claude session to commit, merge and push it"
        # Routine run: Sonnet, not Opus (model-tiers skill).
        timeout 30m claude --print --dangerously-skip-permissions --model claude-sonnet-5-5 \
          "Load the dotfiles-sync skill and follow it. This is the daily automatic run on host ${hostName}; nobody is watching, so do not ask questions." \
          > "$log/sync.log" 2>&1 || true
        if ! in_sync; then
          notify critical "Your local dotfiles changes could not be committed and pushed automatically, so the system was not updated. Details: $log/sync.log"
          exit 1
        fi
        pushed_local_work=true
      fi

      # --max-jobs 0: fetch, never build. Main only moves once the homelab has
      # built it, so this fails only for work the homelab has not seen yet.
      if ! system=$(nix build --no-link --print-out-paths --max-jobs 0 \
        "${dotfiles}#nixosConfigurations.${hostName}.config.system.build.toplevel" \
        2> "$log/rebuild.log"); then
        if $pushed_local_work; then
          notify low "Local dotfiles changes were committed and pushed. They are not built yet, so the system update waits for tonight's build."
          exit 0
        fi
        notify critical "The update was pulled but not applied: part of it is missing from the cache. Details: $log/rebuild.log"
        exit 1
      fi

      # Retry failed downloads/switches even when git already reached main.
      if [ "$(readlink -f /run/current-system)" = "$system" ] \
        && [ "$(readlink -f /nix/var/nix/profiles/system)" = "$system" ]; then
        echo "desired system already active"
        exit 0
      fi
      if command -v health-watch >/dev/null; then
        health-watch maintenance 15 "automatic system activation on ${hostName}" '${hostName}|t3code'
      fi

      # Activation runs as its own system unit. Run from in here it would be a
      # child of the user manager, which the switch reloads: on 2026-10-14
      # that killed this job halfway, leaving the new system running but not
      # set as the boot default. nixos-rebuild uses systemd-run for the same
      # reason. The unit notifies when it is done.
      sudo systemd-run --unit="auto-update-switch-$(date +%s)" --collect --quiet \
        --description="Switch to the system built by the homelab" \
        ${lib.getExe switchScript} "$system" "$(git rev-parse --short HEAD)"
    '';
  };

  # Runs as root, from systemd-run above. Mirrors what nixos-rebuild switch
  # does after building: point the system profile at the new closure, then
  # activate it and install the boot entry.
  switchScript = pkgs.writeShellApplication {
    name = "auto-update-switch";
    runtimeInputs = [
      config.nix.package
      config.systemd.package
      pkgs.coreutils
      pkgs.util-linux
      pkgs.libnotify
    ];
    text = ''
      system=$1
      rev=$2

      notify() { echo "$2"; }

      if ! nix-env --profile /nix/var/nix/profiles/system --set "$system" \
        || ! "$system/bin/switch-to-configuration" switch; then
        notify critical "Switching to $rev failed. Run 'rebuild' to see why; journalctl -b -u 'auto-update-switch-*' has the log."
        exit 1
      fi

      if [ "$(readlink -f /run/booted-system/kernel)" != "$(readlink -f /run/current-system/kernel)" ] \
        || [ "$(readlink -f /run/booted-system/initrd)" != "$(readlink -f /run/current-system/initrd)" ]; then
        ${
          if cfg.rebootForKernel then
            ''
              notify critical "Updated to $rev with a new kernel. Restarting in 5 minutes; 'sudo shutdown -c' cancels."
              shutdown -r +5 "Automatic update: restarting for the new kernel"
              uid=$(id -u ${username})
              runuser -u ${username} -- env "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$uid/bus" \
                notify-send --urgency=critical --app-name="System update" \
                "Restarting in 5 minutes" "A new kernel was installed. Cancel with: sudo shutdown -c" || true
            ''
          else
            ''
              notify critical "Updated to $rev. Restart when convenient: the new kernel is not running yet."
            ''
        }
      else
        notify low "Updated to $rev."
      fi
    '';
  };
in
{
  options.autoUpdate = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Pull the dotfiles and switch to the system the homelab built, once a day.";
    };
    homeNetworkOnly = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Skip the run unless this machine has an address on the home LAN and the connection is not metered.";
    };
    homeNetworkPrefix = lib.mkOption {
      type = lib.types.str;
      default = "192.168.50.";
      description = "IPv4 prefix that identifies the home LAN.";
    };
    rebootForKernel = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Restart five minutes after an update that installed a new kernel or initrd.";
    };
    time = lib.mkOption {
      type = lib.types.str;
      default = "06:00";
      description = "When to run. The nightly build starts at 03:00.";
    };
  };

  config = lib.mkMerge [
    {
      # Trusted on every host that imports this, enabled or not, so a manual
      # `rebuild` also pulls from the LAN. Harmonia advertises priority 20,
      # ahead of cache.nixos.org's 40.
      nix.settings = {
        substituters = [ cacheUrl ];
        trusted-public-keys = [ cacheKey ];
        # Away from home with the VPN down the cache does not answer; give up
        # on it quickly instead of stalling every Nix command.
        connect-timeout = 5;
      };

      # The build server itself, for `--store ssh-ng://nix-builder`. Only the
      # PC's key is authorized there (homelab repo:
      # kubernetes/homelab/config/nix-builder/authorized_keys).
      programs.ssh.extraConfig = ''
        Host nix-builder
          Hostname 192.168.50.100
          Port 2222
          User root
          # Post-quantum host key (mldsa44-ed25519, OpenSSH 10.6) first.
          HostKeyAlgorithms ^ssh-mldsa44-ed25519
      '';
      programs.ssh.knownHosts.nix-builder = {
        hostNames = [ "[192.168.50.100]:2222" ];
        publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICZXiwXcb7cE0HJ5xwjWf6SqL3WFRvnItFstj2rKFmIv";
      };
      programs.ssh.knownHosts.nix-builder-pq = {
        hostNames = [ "[192.168.50.100]:2222" ];
        publicKey = "ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0LWVkMjU1MTkAAAVAFmNgeYb0XKEQ90yDsCcJsRpYs35dmsvx1gyBdwx/VJPNBWfp/Xr/gAJryyrq7NaMsJDhl3MPb88wKOy9bRKupx/FDj3gcBAqRbpusniO40Z5L7UGckXcjcqbTomXIrHtJsCmeSiaDneTug0/5RXEoXXTI2okARwI4Y0+Gn95ho+JycozuGHkqT2K95MUm7N7ufGeTKS2v9u6GqYJW3NmSAhGTky2g3S7AaNrFc2CfU6CJVU1EWWhi59tg5p2DxuOwK7KgbqLeDwz6n8nsVKlcmI6JGYXC2sG2CbkOpA2WxAI82DZ6NNb6bgT0G/DyYyraHRVnTQWgAYY6el1yCuN5jehXj+TL140zgM1pZXX8RYKB0FpdCX54kfKoxQnwgsI31mRZx8ucRpm1PyLNZtWJ7/8hKaDH95C/XlYrcKjcH1apVDM40GBGh5TH4HwiMDT9n+uHHCPB6BOQpU+ecaOYbJS3vffpxVDPCk4HY36RBFbb78nCP5599gv5XWtLaOHQj7/IqZDPXOj+nhBnaEij1GSbdbD7aE2lM0KP/Ui3Dc9SeMa8OjQp3UfAtyJizdBQhhYhIt1v8z1ln4wsGumM+Tzjzu9BNq3ELs+EZo/RF6/PNwgNetW0Sbc+aKoF2FjJQKqi1on4jm0mRTPVfigXT6O4Ec6raGjQRGIGikuYkXfm3kxmgegciBQqxnsfn2QUp3JM6OYFR1gXozkqse3l5oe7/mb7tEtxV2mQECjBQWd4HpAPFX6FFPkenxvSalINAXX/207ZK3w34BD6yxSN9oL8nO/tTy9kqEyr3djL5e1WIrjz95fIHodjr7dTNqmHTQMTE8FDV4s6Wgf8oLZOe/avYwkMqljQFHg4+saRtYDrJNUcvzCUUnq9r/bk2Xz/asDsjTktUDWpopbNa3zfHxdH8KqzVO35IKYlIRk2+D+K3XYhVu4MQaHVj2wCfENyMthIk8NhiFWA4jVp60aFXTD+uS046h1Di40LVl5lHwJF14f8//emHoFhOBUzPVYKz9+D34jVY5HN57hBukNvkVkvjbkg4ZQNhoo+8CdMD9GRgY+EJqq9Necirvx/Hl9JBTj2+l9wLktmJg4mjGOHL6H66yvcCOLyGDWm/G1/l6n4rFwxX4iz8dZ2VSnma2i6WRreNfZHYEJwt7Kak/+soUzt0f3Z2FrcPo8ttlJuZ/rfsL+JuIZxnj/bLLeF3WsZlDZn69j9aUdgEfAHCULf5op642c5whCehTq+/YMFnbVG4BcAcVdzIQp2dq8rEHQFLbCj9MNxWEt0aFpfKnPSrSw0MsSvRsXiCzIxf7gicyWhQRJK84A/5j4ZxuZQn9NRDPxQKH3/m/R+q+JEfmgA7hEjkqd+EInMgkqNU0kXsB8siSdCCD4ZlM2xXewt1WbzILHd4fcYI+2iumZoa9JG+ZLKe7XJFNCSQj6GMRieWxBrT6Lwx7SYpmnyuiAeBGMasFgkFlZx1PdlLaqgVAGSZ6cZUlOwrix4Wk5o5SGFpt12CkUtEpNxrPAuppcXFXIWg3xsuvNNwZ7mkDpg0iFFpWnJP6Kc1xmuLfhZS2VSl/XAtGMco07Y8uBsR3MCSY5fA89rYK7JFnG8X86whjEV+cCx+ssgMvjCNdBqbTsBI7X3fFfbkBviXgZd9w9Up4Qd/R9out3vvuzAFjVMeRHNerzBm1R0WFE2Jx97tYVg4XQ2otE8ohtlIGlaTOkq7NAdLs5zI5gcOp1auMNlpyzLzXHbzehffdNm27HutRHYM7TIebX+fdI+PsnFKB2JaMx";
      };
    }

    (lib.mkIf cfg.enable {
      environment.systemPackages = [ updateScript ];

      # A user unit, not a system one: it works in the user's checkout with
      # the user's SSH key and Claude login, and it can reach the desktop to
      # notify. Activation is handed to a system unit through passwordless sudo.
      # NixOS does not restart user units on a switch, so the job survives
      # its own update.
      systemd.user.services.auto-update = {
        description = "Pull the dotfiles and switch to the system built by the homelab";
        unitConfig = {
          # Never on battery. A desktop has none and always passes.
          ConditionACPower = true;
          ConditionUser = username;
        };
        serviceConfig = {
          Type = "oneshot";
          ExecStart = lib.getExe updateScript;
          Restart = "on-failure";
          RestartSec = "15min";
        };
      };

      systemd.user.timers.auto-update = {
        wantedBy = [ "timers.target" ];
        unitConfig.ConditionUser = username;
        timerConfig = {
          OnCalendar = cfg.time;
          # Asleep or off at that hour: run once after the next wake-up.
          Persistent = true;
          RandomizedDelaySec = "5m";
        };
      };
    })
  ];
}
