{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:

let
  codexHome = "${config.home.homeDirectory}/.codex";
  t3CodexHome = "${config.home.homeDirectory}/.codex-t3";
  # T3 orders runs by time. This PC keeps its RTC in local time
  # (time.hardwareClockInLocalTime), so after a hard reboot the clock can run
  # two hours ahead until NTP corrects it; runs that end in that window look
  # newer than everything after them, and T3 stopped continuing those threads
  # after later restarts (2026-10-23). Wait for NTP, but never block a start.
  t3WaitForClock = pkgs.writeShellScript "t3-code-wait-for-clock" ''
    for _ in $(${pkgs.coreutils}/bin/seq 60); do
      [ "$(${pkgs.systemd}/bin/timedatectl show -p NTPSynchronized --value)" = yes ] && exit 0
      ${pkgs.coreutils}/bin/sleep 1
    done
    echo "t3code: clock not NTP-synchronized after 60 s; starting anyway" >&2
  '';
  t3CodexPrepare = pkgs.writeShellScript "t3-code-codex-prepare" ''
    mkdir -p ${lib.escapeShellArg t3CodexHome}
    if [[ ! -e ${lib.escapeShellArg "${t3CodexHome}/state_5.sqlite"} ]]; then
      ${pkgs.sqlite}/bin/sqlite3 \
        ${lib.escapeShellArg "${codexHome}/state_5.sqlite"} \
        ".backup '${t3CodexHome}/state_5.sqlite'"
    fi
  '';
  # Grok Build (the `grok` CLI from llm-agents, see modules/home-manager/ai.nix)
  # and Cursor (@cursor/sdk, bundled with T3) are built-in T3 providers, but
  # they start switched off. Both run on Erik's SuperGrok plan (grok.com and
  # cursor.com share one xAI account). settings.json is the server's own
  # mutable state, so only flip these flags and keep the rest; the server
  # watches the file and applies the change without a restart. The logins are
  # not declarative: grok keeps its OAuth token in ~/.grok/auth.json (`grok
  # login --oauth`), Cursor's browser sign-in lives in T3's credential store.
  # Antigravity (Google's ACP agent, erik.frankling@gmail.com) also starts off;
  # T3 installs its runtime and signs it in from Settings > Providers.
  t3EnableProviders = pkgs.writeShellApplication {
    name = "t3code-enable-providers";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.jq
    ];
    text = ''
      file="$HOME/.t3/userdata/settings.json"
      current='{}'
      if [ -e "$file" ]; then
        if ! current=$(jq -e . "$file" 2>/dev/null); then
          echo "t3code: cannot parse $file, leaving it alone" >&2
          exit 0
        fi
      fi
      # storageCleanup.worktreeOnMerge (Erik, 2026-11-12: a worktree goes once
      # its work is merged): T3's own hourly cleanup removes a thread's
      # worktree when its PR is merged or it has no commits beyond the default
      # branch, and keeps any with uncommitted changes (worktreeKeepWhen's
      # default). Logs and browser artifacts keep their default: never deleted.
      filter='.providers.grok.enabled == true and .providers.cursor.enabled == true and .providerInstances.antigravity.enabled == true and .providerInstances.antigravity.config.binaryPath == "~/.nix-profile/bin/agy" and .storageCleanup.worktreeOnMerge == true'
      if jq -e "$filter" <<<"$current" >/dev/null; then
        exit 0
      fi
      mkdir -p "$(dirname "$file")"
      jq '.providers.grok.enabled = true | .providers.cursor.enabled = true | .providerInstances.antigravity.driver = "antigravity" | .providerInstances.antigravity.enabled = true | .providerInstances.antigravity.config.binaryPath = "~/.nix-profile/bin/agy" | .storageCleanup.worktreeOnMerge = true' \
        <<<"$current" >"$file.tmp"
      mv "$file.tmp" "$file"
      echo "t3code: enabled the Grok, Cursor and Antigravity providers and worktree cleanup on merge in $file"
    '';
  };
  # The server is keep-old: a rebuild never restarts it, because a restart
  # kills every running agent (the new server stops the old agent scopes),
  # including background subagents of long sessions. On 2026-11-09 agents
  # that had deployed fork changes restarted it by hand three times in two
  # hours, each time killing 10-15 multi-hour Opus subagents of other threads.
  # So the restart that puts a new build live is this unit's: activation
  # queues it when the unit changed, and it restarts the server only once no
  # agent is working. Agents cannot restart it themselves (the systemctl guard
  # in modules/nixos/agent-priority). Erik restarts it whenever he likes.
  t3codeMarkStarted = pkgs.writeShellScript "t3-code-mark-started" ''
    ${pkgs.coreutils}/bin/readlink -f "$HOME/.config/systemd/user/t3code.service" >"$XDG_RUNTIME_DIR/t3code-running-unit" || true
  '';
  t3codeRestartWhenIdle = pkgs.writeShellApplication {
    name = "t3code-restart-when-idle";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.findutils
      pkgs.gawk
      pkgs.sqlite
      pkgs.systemd
    ];
    text = ''
      unit_file="$HOME/.config/systemd/user/t3code.service"
      stamp="$XDG_RUNTIME_DIR/t3code-running-unit"
      db="$HOME/.t3/userdata/statev2.sqlite"
      agents=/sys/fs/cgroup/user.slice/user-$(id -u).slice/user@$(id -u).service/app.slice/app-t3code.slice/app-t3code-agents.slice

      pending() {
        systemctl --user is-active --quiet t3code.service \
          && [ "$(readlink -f "$unit_file")" != "$(cat "$stamp" 2>/dev/null)" ]
      }
      cpu_usec() { awk '$1 == "usage_usec" { print $2 }' "$agents/cpu.stat" 2>/dev/null || echo 0; }

      # Busy when any of these holds; prints why.
      busy() {
        local runs recent used
        # A T3 run (turn) that is queued, running or waiting on a request.
        # One older than 12 hours is more likely stuck than working, and must
        # not hold the restart forever; the checks below still see real work.
        runs=$(sqlite3 -readonly "file:$db?mode=ro" \
          "select count(*) from orchestration_v2_projection_runs where status in ('pending','running','waiting') and requested_at > strftime('%Y-%m-%dT%H:%M:%fZ', 'now', '-12 hours');" \
          2>/dev/null || echo "?")
        if [ "$runs" != 0 ]; then echo "$runs active T3 run(s)"; return 0; fi
        # Background subagents keep working after their parent's turn ended;
        # they write their transcripts on every step (a Bash call lasts at
        # most 10 minutes).
        recent=$(find "$HOME/.claude/projects" "$HOME/.codex/sessions" -name '*.jsonl' -mmin -10 2>/dev/null | head -1)
        if [ -n "$recent" ]; then echo "agent transcript written in the last 10 minutes ($recent)"; return 0; fi
        # Builds, tests and other long commands an agent left running.
        used=$(( ($(cpu_usec) - cpu_before) / 1000000 ))
        if [ "$used" -ge 15 ]; then echo "agents used $used s CPU in the last minute"; return 0; fi
        return 1
      }

      last=""
      while pending; do
        cpu_before=$(cpu_usec)
        sleep 60
        pending || break
        if reason=$(busy); then
          [ "$reason" = "$last" ] || echo "Waiting: $reason"
          last=$reason
          continue
        fi
        echo "No agent is working; restarting t3code.service on the new build"
        systemctl --user restart t3code.service
        exit 0
      done
      echo "t3code.service already runs its current unit; nothing to do"
    '';
  };
  # Runs as ExecStop of t3code.service, i.e. only when systemd is stopping the
  # unit (systemctl stop/restart, t3 doctor, a reboot). Tells health-watch and
  # Alertmanager that the outage is expected so no repair session starts for
  # it (Erik, 2026-10-23: "when you do a restart, mark in the alert system
  # that this is expected"). A crash does not go through a stop job, so it
  # still alerts. Everything is best effort: it must never block a stop.
  t3codeExpectStop = pkgs.writeShellApplication {
    name = "t3code-expect-stop";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.curl
      pkgs.gnugrep
      pkgs.jq
      pkgs.systemd
    ];
    text = ''
      # Only for a deliberate stop: a stop or restart job is queued for the unit.
      if ! systemctl --user list-jobs --no-legend 2>/dev/null \
        | grep -Eq 't3code\.service +(stop|restart)'; then
        exit 0
      fi
      # t3code itself, and the transient build units (voice-apk-build8, ...)
      # that the restart kills along with the agent sessions that started them.
      unit_regex='t3code|.*-build[0-9]*'
      ${config.home.homeDirectory}/.nix-profile/bin/health-watch maintenance 20 \
        "t3code.service is being stopped (restart, deploy or t3 doctor)" \
        't3code|-build[0-9]*$' || true
      # Log-based alerts stay active for 30 minutes after the event, so the
      # silence has to outlive that.
      now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
      end=$(date -u -d '+45 minutes' +%Y-%m-%dT%H:%M:%SZ)
      jq -n --arg start "$now" --arg end "$end" --arg re "$unit_regex" '{
        matchers: [
          {name: "alertname", value: "SystemdUnitFailed", isRegex: false, isEqual: true},
          {name: "host_name", value: "pc", isRegex: false, isEqual: true},
          {name: "service_name", value: $re, isRegex: true, isEqual: true}],
        startsAt: $start, endsAt: $end, createdBy: "t3code-expect-stop",
        comment: "t3code.service is being stopped on purpose"}' \
        | curl -fsS --max-time 10 -X POST -H 'Content-Type: application/json' \
          -d @- https://alertmanager.erikfrankling.duckdns.org/api/v2/silences \
          >/dev/null || true
    '';
  };
in
{
  imports = [
    ../../modules/home-manager
    ../../modules/home-manager/desktop.nix
    ../../modules/home-manager/print
    ../../modules/home-manager/vm-host.nix
    ../../modules/home-manager/wayvnc.nix
    ../../modules/home-manager/computer-use
    ../../modules/home-manager/ibus-native-seat.nix
    ../../modules/home-manager/auto-update
    ../../modules/home-manager/dev-preview
    ../../modules/home-manager/notify # phone notifications skill
    ../../modules/home-manager/company-brain.nix
    ../../modules/home-manager/canvas-archive.nix
    ../../modules/home-manager/school-sync
    ../../modules/home-manager/x-graph.nix
    ../../modules/home-manager/search-sync.nix
    ../../modules/home-manager/fleet-push-creds.nix
    ../../modules/home-manager/machines
    ../../modules/home-manager/heavy # `heavy`: heavy agent work on the homelab worker (pc only: on samsung-ablo it would copy Ablo code to the homelab)
    ../../modules/home-manager/t3-android-release # Android release of the T3 fork without GitHub Actions
    ../../modules/home-manager/bro
    ../../modules/home-manager/ponytail # smallest-complete-change skills for every harness
    ../../modules/home-manager/todo-nudge # wake the personal agent while its to-do list has actionable items
    ../../modules/home-manager/speak # the personal agent may talk out loud on the PC speakers
    ../../modules/home-manager/calendar # calendar-next + meeting reminders spoken on the PC speakers
    ../../modules/home-manager/wake-speaker.nix # the wake-up alarm plays on the JBL through this PC
    ../../modules/home-manager/wake-desktop # PC desktop app for solving wake-up alarm math challenges
    inputs.time.homeManagerModules.agent-v2
    # ../../modules/home-manager/noctalia.nix
  ];

  programs.agent-desktop.enable = true;
  speak.speakers = true;

  # Agents read email codes from Thunderbird on this machine.
  thunderbird.autostart = true;

  # This machine drives the nightly flake update and the homelab build.
  autoUpdateNightly.enable = true;

  # Time v2: what is on screen, input counts, lock, power and network each
  # minute, to the local Alloy, which forwards to Time in the cluster. Commits
  # and PRs every 15 minutes, and the nightly off-cluster backup of Time's
  # database (with a restore test) lands in ~/backups/time on this machine.
  # Input counts come from physical devices only, so the AI computer-use
  # sessions on this machine do not count as Erik being here.
  services.time-agent-v2 = {
    enable = true;
    device = "pc";
    collect.enable = true;
    backup.enable = true;
  };

  # Keep T3's mutable Codex database separate while sharing the authenticated
  # account, configuration, sessions, and user extensions.
  # Time as an MCP server for the personal agent only (a project-level
  # .mcp.json, so no other session sees it). The bearer token comes from
  # $TIME_MCP_TOKEN, which the claude launcher
  # (modules/home-manager/executor-harness.nix) sets for sessions started
  # in this folder. Server: homelab time-v2, github.com/ErikFrankling/time.
  personalAgent.mcpServers.time = {
    type = "http";
    url = "https://time.erikfrankling.duckdns.org/mcp";
    headers.Authorization = "Bearer \${TIME_MCP_TOKEN}";
  };
  # One search over everything (mail, every agent session, Obsidian, Canvas,
  # X/Discord, the brain): Onyx on the homelab, tool search_indexed_documents.
  # Token: $SEARCH_MCP_TOKEN (read:search), set like TIME_MCP_TOKEN above.
  # Every other agent reaches the same tool through Executor (app "search").
  personalAgent.mcpServers.search = {
    type = "http";
    url = "https://search.erikfrankling.duckdns.org/mcp/";
    headers.Authorization = "Bearer \${SEARCH_MCP_TOKEN}";
  };

  home.file = {
    ".codex-t3/auth.json".source = config.lib.file.mkOutOfStoreSymlink "${codexHome}/auth.json";
    ".codex-t3/config.toml".source = config.lib.file.mkOutOfStoreSymlink "${codexHome}/config.toml";
    ".codex-t3/sessions".source = config.lib.file.mkOutOfStoreSymlink "${codexHome}/sessions";
    ".codex-t3/archived_sessions".source =
      config.lib.file.mkOutOfStoreSymlink "${codexHome}/archived_sessions";
    ".codex-t3/attachments".source = config.lib.file.mkOutOfStoreSymlink "${codexHome}/attachments";
    ".codex-t3/skills".source = config.lib.file.mkOutOfStoreSymlink "${codexHome}/skills";
    ".codex-t3/rules".source = config.lib.file.mkOutOfStoreSymlink "${codexHome}/rules";
    ".codex-t3/plugins".source = config.lib.file.mkOutOfStoreSymlink "${codexHome}/plugins";
  }
  # math-video skill lives in the mathvid repo (~/projects/mathvid/skill); a live
  # symlink so improvements to the workflow doc apply without a rebuild.
  //
    lib.genAttrs
      [
        ".claude/skills/math-video"
        ".agents/skills/math-video"
        ".codex/skills/math-video"
      ]
      (_: {
        source = config.lib.file.mkOutOfStoreSymlink "/home/erikf/projects/mathvid/skill";
      })
  # Claude Code lists math-video only in the mathvid repo (and the personal
  # agent); every other session has it off (ai.nix, claudeManagedSettings).
  // {
    "projects/mathvid/.claude/settings.json".text = builtins.toJSON {
      skillOverrides.math-video = "on";
    };
  };

  home.packages = with pkgs; [
    prismlauncher
    # Local models run on this machine only; the laptops run no AI (Erik,
    # 2026-11-09). Moved here from modules/home-manager/ai.nix.
    lmstudio
  ];

  # VNC into this desktop from the laptop and the phone (LAN/tailnet only —
  # the ports are opened on eno1 alone in configuration.nix). One port per
  # view because wayvnc captures one output per process: 5900 is both 4K
  # monitors side by side (fine on the laptop), 5901/5902 are the single
  # monitors (what the phone wants — half the pixels, and AVNC fits the
  # remote resolution to the screen). Monitor names match the hyprland
  # monitors block below.
  wayvnc.instances = [
    {
      name = "desktop";
      port = 5900;
    }
    {
      name = "left";
      port = 5901;
      output = "DP-3";
    }
    {
      name = "right";
      port = 5902;
      output = "HDMI-A-1";
    }
  ];

  systemd.user.services.t3code = {
    Unit.Description = "T3 Code web server";
    # Rebuilds update CLI dependencies too. Restarting this server kills
    # every running agent; t3code-restart-when-idle (below) applies an update
    # once no agent is working. In particular, rebuilding the MCP adapter
    # patch does not repair live Codex sessions. See
    # research/t3code-executor-activation.md.
    Unit.X-SwitchMethod = "keep-old";
    # Tells `t3 service status` / `t3 doctor` that Nix owns this unit, so t3
    # reports it healthy instead of trying to re-render it (fork: bootService.ts).
    Unit.X-T3-Externally-Managed = "true";

    Service = {
      ExecStartPre = [
        "${t3WaitForClock}"
        "${t3CodexPrepare}"
        # Records which unit file this server started from, so
        # t3code-restart-when-idle knows whether a newer one waits.
        "-${t3codeMarkStarted}"
      ];
      ExecStart = "${pkgs.t3code}/bin/t3 serve --host 0.0.0.0 --port 3773";
      # Marks every deliberate stop as expected for health-watch/Alertmanager.
      ExecStop = "-${lib.getExe t3codeExpectStop}";
      Environment = [
        # `t3 doctor` and `t3 service` only treat a unit as theirs when it
        # names the data directory in T3CODE_HOME (the default, ~/.t3). Without
        # it doctor cannot pause the server for database maintenance.
        "T3CODE_HOME=${config.home.homeDirectory}/.t3"
        "CODEX_HOME=${t3CodexHome}"
        # LAN/VPN-only deployment: serve without pairing, cookies, or tokens.
        "T3CODE_UNSAFE_NO_AUTH=1"
        # Android dictation uploads AAC; the fork decodes it for local-stt.
        "T3CODE_FFMPEG=${lib.getExe pkgs.ffmpeg-headless}"
        # Read aloud: small voice = Kokoro on the homelab GTX 1060 (af_heart,
        # 1.2x), big voice = Higgs through llama-swap (erik, 1.0x). The other
        # defaults (summary model, Higgs) live in the fork; see
        # research/read-aloud/2026-10-18.
        "T3CODE_READ_ALOUD_SMALL_TTS_URL=https://kokoro.erikfrankling.duckdns.org/v1/audio/speech"
        "T3CODE_READ_ALOUD_SMALL_VOICE=af_heart"
        "T3CODE_READ_ALOUD_SMALL_SPEED=1.2"
        # Native push to Erik's T3 app (the fork's apps/server/src/erikPush.ts):
        # agents' notify-erik / Executor notify send through /api/push/send.
        "T3CODE_FCM_SERVICE_ACCOUNT_FILE=/run/secrets/t3code-fcm-service-account"
      ];
      Restart = "on-failure";
      RestartSec = 5;
      # t3 exits 130 (128 + SIGINT, the Effect runtime's interrupt exit) when
      # systemd stops it. Without this every stop is recorded as "Failed with
      # result 'exit-code'" and the homelab SystemdUnitFailed alert fires.
      SuccessExitStatus = "130";
      WorkingDirectory = config.home.homeDirectory;
    };

    Install.WantedBy = [ "default.target" ];
  };

  systemd.user.services.t3code-restart-when-idle = {
    Unit.Description = "Restart T3 Code on its new build once no agent is working";
    # Activation must not restart this one either: it would lose its wait.
    Unit.X-SwitchMethod = "keep-old";
    Service = {
      Type = "oneshot";
      ExecStart = lib.getExe t3codeRestartWhenIdle;
      TimeoutStartSec = "infinity";
    };
  };

  # After a rebuild changed t3code.service, queue the idle restart. A running
  # instance keeps waiting and restarts onto whatever the unit is by then.
  home.activation.t3codeRestartWhenIdle = lib.hm.dag.entryAfter [ "reloadSystemd" ] ''
    export XDG_RUNTIME_DIR="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    if [ "$(${pkgs.coreutils}/bin/readlink -f "$HOME/.config/systemd/user/t3code.service")" \
      != "$(cat "$XDG_RUNTIME_DIR/t3code-running-unit" 2>/dev/null)" ]; then
      echo "t3code.service changed; it restarts once no agent is working (journalctl --user -u t3code-restart-when-idle)"
      run ${pkgs.systemd}/bin/systemctl --user start --no-block t3code-restart-when-idle.service || true
    fi
  '';

  home.activation.t3codeEnableProviders = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run ${lib.getExe t3EnableProviders}
  '';

  home.sessionVariables = {
    # LIBSEAT_BACKEND = "logind";
    # AQ_DRM_DEVICES = "/dev/dri/card1"; # Disabled: crashes when card1 is missing
    # HYPRLAND_TRACE = "1";
    # AQ_TRACE = "1";
    # MESA_LOADER_DRIVER_OVERRIDE="radeonsi";
    # EGL_PLATFORM="GBM";
    # WLR_NO_HARDWARE_CURSORS="1";
  };

  # wayland.windowManager.hyprland.settings = {
  #   # mouse = {
  #   #   sensitivity = "0.2";
  #   #   scroll_factor = "0.5";
  #   # };
  #
  #   device = [
  #     {
  #       name = "tshort-dactyl-manuform-(5x6)";
  #       kb_layout = "us";
  #     }
  #     {
  #       name = "logitech-g512-carbon-tactile";
  #       kb_layout = "se";
  #     }
  #   ];
  # };

  hyprland =
    let
      monitor_1 = "HDMI-A-1";
      monitor_2 = "DP-3";
    in
    {
      keyboards = [
        {
          name = "erik-frankling-dactyl_manuform_5x6_64";
          kb_layout = "us, se";
          multilang = true;
        }
        {
          name = "logitech-g512-carbon-tactile";
          kb_layout = "se";
          multilang = false;
        }
      ];
      monitors = [
        {
          name = monitor_1;
          width = 3840;
          height = 2160;
          # width = 2560;
          # height = 1440;
          refreshRate = 60;
          x = 1920;
          # x = 2560;
          scale = "2";
        }
        {
          name = monitor_2;
          width = 3840;
          height = 2160;
          # width = 2560;
          # height = 1440;
          refreshRate = 60;
          x = 0;
          scale = "2";
        }
      ];
      initWindows = [
        {
          exec = "kitty";
          monitor = monitor_1;
          workspace = 1;
        }
        {
          exec = "kitty";
          monitor = monitor_1;
          workspace = 2;
        }
        {
          exec = "firefox";
          monitor = monitor_1;
          workspace = 3;
        }
        {
          exec = "obsidian";
          monitor = monitor_2;
          workspace = 9;
        }
        {
          exec = "webcord";
          monitor = monitor_2;
          workspace = 10;
        }
        {
          exec = "spotify";
          monitor = monitor_2;
          workspace = 10;
        }
      ];

      workspaces = [
        {
          ID = 1;
          monitor = monitor_1;
          default = true;
        }
        {
          ID = 2;
          monitor = monitor_1;
        }
        {
          ID = 3;
          monitor = monitor_1;
        }
        {
          ID = 9;
          monitor = monitor_2;
        }
        {
          ID = 10;
          monitor = monitor_2;
          # default = true;
        }
      ];
    };
}
