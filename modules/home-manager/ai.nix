{
  config,
  osConfig,
  pkgs,
  otherPkgs,
  lib,
  inputs,
  hostName,
  ...
}:

let
  system = pkgs.stdenv.hostPlatform.system;
  agentDesktopEnabled = config.programs.agent-desktop.enable or false;

  # Relaunches the T3 desktop window on the package given as $1, at a calm
  # moment (see relaunchT3Desktop below). Gives up after 3 hours; the next
  # rebuild or Erik's own restart picks the new package up anyway.
  t3codeDesktopRelaunch = pkgs.writeShellApplication {
    name = "t3code-desktop-relaunch";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gnugrep
      pkgs.jq
      pkgs.procps
      pkgs.systemd
      pkgs.dconf
    ];
    text = ''
      new=$1
      hyprctl=/run/current-system/sw/bin/hyprctl
      t3=${pkgs.t3code}/bin/t3
      for _ in $(seq 1 360); do
        pid=$(pgrep -u "$USER" -f -- "electron --password-store=basic /nix/store/.*-t3code-unwrapped-" | head -1 || true)
        # Closed, or already on the new package: nothing to do.
        if [ -z "$pid" ] || grep -qa -- "$new" "/proc/$pid/cmdline"; then exit 0; fi
        signature=""
        for socket in "/run/user/$(id -u)"/hypr/*; do
          [ -e "$socket" ] && signature=$(basename "$socket") && break
        done
        [ -n "$signature" ] || exit 0
        export HYPRLAND_INSTANCE_SIGNATURE=$signature
        focused=$("$hyprctl" activewindow -j 2>/dev/null | jq -r '.class // ""' || true)
        recording=$("$t3" app dictation --status 2>/dev/null | jq -r '.recording // false' || echo false)
        if [ "$focused" != com.t3tools.T3Code ] && [ "$recording" != true ]; then
          # Electron takes light or dark from the portal once, at start.
          if [ "$(dconf read /org/gnome/desktop/interface/color-scheme)" = "'prefer-dark'" ] \
            && ! busctl --user call org.freedesktop.portal.Desktop /org/freedesktop/portal/desktop \
              org.freedesktop.portal.Settings ReadOne ss org.freedesktop.appearance color-scheme \
              | grep -q 'v u 1'; then
            echo "The portal does not report dark; restarting it"
            systemctl --user restart xdg-desktop-portal-gtk.service xdg-desktop-portal.service || true
            sleep 3
          fi
          echo "Relaunching the T3 Code desktop app (pid $pid) on $new"
          kill -TERM "$pid" || true
          for _ in $(seq 1 30); do kill -0 "$pid" 2>/dev/null || break; sleep 0.5; done
          # Workspace 1 is Erik's: the window rule in modules/home-manager/hyprland
          # places the window there, and the exec rule makes it hold when this
          # script is not the one placing it. The loop below is the backstop.
          if "$hyprctl" version | grep -q 'Hyprland 0.56'; then
            "$hyprctl" dispatch exec '[workspace 1 silent] t3code-desktop' >/dev/null
          else
            "$hyprctl" dispatch "hl.dsp.exec_cmd('t3code-desktop', { workspace = '1 silent' })" >/dev/null
          fi
          # 2026-10-25: this relaunch ran with focus on the headless AGENT-1
          # output and the window opened on workspace `agent`. Never leave the
          # main window on an agent workspace.
          for _ in $(seq 1 60); do
            sleep 1
            address=$("$hyprctl" clients -j | jq -r '[.[] | select(.class == "com.t3tools.T3Code" and (.title | startswith("T3 Code — Speak reply") | not)) | select(.workspace.name == "agent" or .workspace.name == "agent-park")] | first | .address // empty' 2>/dev/null || true)
            if [ -n "$address" ]; then
              echo "T3 Code window $address opened on an agent workspace; moving it to workspace 1"
              if "$hyprctl" version | grep -q 'Hyprland 0.56'; then
                "$hyprctl" dispatch movetoworkspacesilent "1,address:$address" >/dev/null
              else
                "$hyprctl" dispatch "hl.dsp.window.move({ workspace = '1', follow = false, window = 'address:$address' })" >/dev/null
              fi
            fi
            # Settled: the main window exists and is on workspace 1.
            if "$hyprctl" clients -j | jq -e 'any(.[]; .class == "com.t3tools.T3Code" and .workspace.id == 1)' >/dev/null 2>&1; then break; fi
          done
          exit 0
        fi
        sleep 30
      done
      echo "No calm moment in 3 hours; leaving the window as it is"
    '';
  };
  codexFromLlmAgents = inputs.llm-agents.packages.${system}.codex;
  codexRelease = pkgs.callPackage ../../packages/codex-release.nix { };
  codexCliUpstream =
    if lib.versionOlder codexFromLlmAgents.version codexRelease.version then
      codexRelease
    else
      codexFromLlmAgents;
  claudeCliUpstream = inputs.llm-agents.packages.${system}.claude-code;
  # Before Executor: each harness launched the computer-use MCP over stdio
  # itself. Computer use now reaches every agent through Executor instead.
  # agentDesktopHarnesses = import ./computer-use/harness-integration.nix {
  #   inherit pkgs lib;
  #   runtimePackage = config.programs.agent-desktop.package;
  #   codexPackage = codexCliUpstream;
  #   claudePackage = claudeCliUpstream;
  # };
  # codexCli = if agentDesktopEnabled then agentDesktopHarnesses.codex else codexCliUpstream;
  # claudeCli = if agentDesktopEnabled then agentDesktopHarnesses.claude else claudeCliUpstream;
  executorKeyFile =
    if hostName == "samsung-ablo" then
      "/run/secrets/executor-work-api-key"
    else
      osConfig.sops.secrets.executor-api-key.path;
  executorHarnesses = import ./executor-harness.nix {
    inherit pkgs lib;
    keyFile = executorKeyFile;
    unattended = hostName == "samsung-ablo";
    url =
      if hostName == "samsung-ablo" then
        "http://localhost:4788/mcp"
      else
        "https://executor.erikfrankling.duckdns.org/mcp";
    timeMcpTokenFile = osConfig.sops.secrets.time-mcp-token.path or null;
    searchMcpTokenFile = osConfig.sops.secrets.search-mcp-token.path or null;
    codexPackage = codexCliUpstream;
    claudePackage = claudeCliUpstream;
    # Computer use on this host: agent browser (Playwright), Cua Driver and
    # the agent seat. Local stdio, so screenshots reach the model directly.
    inherit localMcpServers;
    # Claude Code: only `browser` (the authentication path) at launch; cua and
    # agent-seat come with the computer-use subagent (computer-use/default.nix).
    claudeLocalMcpServers = builtins.removeAttrs localMcpServers [
      "cua"
      "agent-seat"
    ];
  };
  localMcpServers =
    lib.optionalAttrs agentDesktopEnabled config.programs.agent-desktop.mcpServers
    // lib.optionalAttrs (hostName == "samsung-ablo") {
      # Native desktop MCP manages Environments; saved login items use `op`.
      onepassword = {
        command = "${osConfig.programs._1password-gui.package}/share/1password/1password-mcp";
        args = [ ];
        env = { };
      };
    };
  # Claude Code settings this config owns, merged into each account's mutable
  # settings.json (Claude writes its own /config choices there too). Each one
  # cuts every session's starting context (measured 2026-11-17, first-call
  # input tokens of a fresh session; see the commit):
  # - enableArtifact: the Artifact tool is ~8.8k tokens and was called in 4 of
  #   ~1900 sessions in two weeks; T3's html_preview/html_render show pages.
  #   User-level off cannot be turned back on by a project.
  # - enableWorkflows: the Workflow tool is ~2.1k tokens (3 sessions in two
  #   weeks). A project turns it back on with `"enableWorkflows": true` in its
  #   .claude/settings.json.
  # - plugins: frontend-design and claude-md-management (unused or not wanted
  #   in every session), basecamp (duplicates the basecamp user skill).
  # - skillOverrides: "name-only" lists a skill without its description,
  #   "user-invocable-only" keeps /name for Erik only, "off" hides it; a
  #   project's .claude/settings.json can set "on" again (that is how
  #   systems-check etc. stay on in ~/.dotfiles and its clones, and in the
  #   personal agent).
  claudeManagedSettings = {
    cleanupPeriodDays = 36500;
    enableArtifact = false;
    enableWorkflows = false;
    enabledPlugins = {
      "frontend-design@claude-plugins-official" = false;
      "claude-md-management@claude-plugins-official" = false;
      "basecamp@37signals" = false;
    };
    skillOverrides = {
      # Domain skills: only in the projects that use them.
      systems-check = "off";
      nix-update-doctor = "off";
      dotfiles-sync = "off";
      math-video = "off";
      basecamp = "off";
      # Rare or self-explanatory: the name is enough.
      screen-recording = "name-only";
      dataviz = "name-only";
      claude-api = "name-only";
      code-review = "name-only";
      update-config = "name-only";
      loop = "name-only";
      run = "name-only";
      simplify = "name-only";
      security-review = "name-only";
      workflow-authoring = "name-only";
      # Commands Erik types himself.
      bro = "user-invocable-only";
      init = "user-invocable-only";
      keybindings-help = "user-invocable-only";
      fewer-permission-prompts = "user-invocable-only";
      plugin-authoring = "user-invocable-only";
      # Only for the Artifact tool, which is off.
      artifact-design = "off";
      artifact-diagramming = "off";
    };
  };
  codexCli = executorHarnesses.codex;
  claudeCli = executorHarnesses.claude;
  # Upstream reworked the launcher on 2026-08-13: the computer-use variant now
  # builds Rust feature helpers whose source filter drops Cargo.lock, so it fails
  # to build, and start.sh no longer has the plugin-cache lines patched below.
  # Until that is fixed upstream, install plain codex-desktop from the flake.
  codexDesktopUpstream = inputs.codex-desktop-linux.packages.${system}.codex-desktop;
  codexDesktop = codexDesktopUpstream;

  # Computer-use MCP wiring. Needs codex-desktop-computer-use-ui, which is broken
  # upstream right now. Re-enable this whole block together with the package above.
  #   computerUseMcpConfig = pkgs.writeText "codex-computer-use-mcp.json" (
  #     builtins.toJSON {
  #       mcpServers.computer-use = {
  #         command = "./bin/codex-computer-use-linux";
  #         args = [ "mcp" ];
  #         cwd = ".";
  #         env.CODEX_COMPUTER_USE_SCREENSHOT_BACKEND = "gnome-screenshot";
  #       };
  #     }
  #   );
  #   codexDesktop = codexDesktopUpstream.overrideAttrs (old: {
  #     postInstall = (old.postInstall or "") + ''
  #       computer_use_plugin="$out/opt/codex-desktop/resources/plugins/openai-bundled/plugins/computer-use"
  #       install -m 0644 ${computerUseMcpConfig} "$computer_use_plugin/.mcp.json"
  #
  #       # The launcher only compared the helper binaries before deciding whether
  #       # to refresh the user plugin cache. Include the MCP manifest so changes to
  #       # its environment reach the app-server as well.
  #       substituteInPlace "$out/opt/codex-desktop/start.sh" \
  #         --replace-fail \
  #           $'local source_backend="$source_plugin/bin/codex-computer-use-linux"\n    local source_cosmic_helper="$source_plugin/bin/codex-computer-use-cosmic"' \
  #           $'local source_backend="$source_plugin/bin/codex-computer-use-linux"\n    local source_cosmic_helper="$source_plugin/bin/codex-computer-use-cosmic"\n    local source_mcp="$source_plugin/.mcp.json"' \
  #         --replace-fail \
  #           $'local cache_backend\n    local cache_cosmic_helper' \
  #           $'local cache_backend\n    local cache_cosmic_helper\n    local cache_mcp' \
  #         --replace-fail \
  #           $'cache_backend="$cache_plugin/bin/codex-computer-use-linux"\n    cache_cosmic_helper="$cache_plugin/bin/codex-computer-use-cosmic"' \
  #           $'cache_backend="$cache_plugin/bin/codex-computer-use-linux"\n    cache_cosmic_helper="$cache_plugin/bin/codex-computer-use-cosmic"\n    cache_mcp="$cache_plugin/.mcp.json"' \
  #         --replace-fail \
  #           'cmp -s "$source_cosmic_helper" "$cache_cosmic_helper"; then' \
  #           $'cmp -s "$source_cosmic_helper" "$cache_cosmic_helper" && \\\n        cmp -s "$source_mcp" "$cache_mcp"; then'
  #     '';
  #   });
  codexFirefoxShim = pkgs.writeShellScriptBin "firefox" ''
    unset LD_LIBRARY_PATH
    exec /run/current-system/sw/bin/firefox "$@"
  '';
  codexGnomeScreenshotShim = pkgs.writeShellScriptBin "gnome-screenshot" ''
    case "$#:$1" in
      1:--version)
        echo "gnome-screenshot compatibility wrapper (grim)"
        ;;
      2:-f)
        exec ${pkgs.grim}/bin/grim "$2"
        ;;
      *)
        echo "usage: gnome-screenshot --version | gnome-screenshot -f FILE" >&2
        exit 2
        ;;
    esac
  '';
  codexYdotool = pkgs.ydotool.overrideAttrs (_old: {
    version = "2025-12-22";
    src = pkgs.fetchFromGitHub {
      owner = "ReimuNotMoe";
      repo = "ydotool";
      rev = "708e96ff27e381a8c549418a9d34cdde12305317";
      hash = "sha256-Ai1w9Cg7oc8ljmf4oR+VqhnMbFon3g6bMGMXlJp46hI=";
    };
    patches = [ ];
    postPatch = ''
      substituteInPlace Daemon/ydotoold.c \
        --replace-fail /usr/bin/xinput ${pkgs.xinput}/bin/xinput
      substituteInPlace Daemon/systemd/ydotoold.service.in \
        --replace-fail /usr/bin/kill ${pkgs.util-linux}/bin/kill
    '';
  });
  computerUseSessionVariables = {
    CODEX_COMPUTER_USE_SCREENSHOT_BACKEND = "gnome-screenshot";
    YDOTOOL_SOCKET = "$XDG_RUNTIME_DIR/.ydotool_socket";
  };
  codexDesktopCleanExternalOpen = pkgs.symlinkJoin {
    name = "${codexDesktop.name}-clean-external-open";
    paths = [ codexDesktop ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      rm -f "$out/bin/codex-desktop"
      makeWrapper "${codexDesktop}/opt/codex-desktop/start.sh" "$out/bin/codex-desktop" \
        --set CODEX_COMPUTER_USE_SCREENSHOT_BACKEND gnome-screenshot \
        --prefix PATH : "${
          pkgs.lib.makeBinPath (
            with pkgs;
            [
              bash
              coreutils
              curl
              findutils
              gawk
              gnugrep
              gnused
              nodejs
              procps
              python3
              systemd
              xdg-utils
            ]
          )
        }" \
        --prefix PATH : "/run/current-system/sw/bin" \
        --prefix PATH : "/etc/profiles/per-user/\$(whoami)/bin" \
        --prefix PATH : "${codexGnomeScreenshotShim}/bin" \
        --prefix PATH : "${codexFirefoxShim}/bin"

      desktopFile="$out/share/applications/codex-desktop.desktop"
      if [ -e "$desktopFile" ]; then
        target="$(readlink -f "$desktopFile")"
        rm -f "$desktopFile"
        substitute "$target" "$desktopFile" \
          --replace-fail "${codexDesktop}/bin/codex-desktop" "$out/bin/codex-desktop"
      fi
    '';
    meta = codexDesktop.meta or { };
  };
in
{
  imports = [
    inputs.codex-desktop-linux.homeManagerModules.default
    ./omp
    ./t3code-connection.nix
    ./cliproxy
  ];

  nixpkgs.config.allowBroken = true;

  # Erik removed these obsolete/broken Codex MCP connections (2026-11-15).
  # Use Codex's own config editor; the rest of its mutable config stays intact.
  home.activation.removeRetiredCodexMcp = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    for server in node_repl cloudflare-api agent-seat neptune-dxp naia-bot; do
      ${codexCliUpstream}/bin/codex mcp remove "$server"
    done
    if ${pkgs.gnugrep}/bin/grep -Fq '[plugins."neptune-dxp@neptune-dxp-marketplace"]' "$HOME/.codex/config.toml"; then
      ${codexCliUpstream}/bin/codex plugin remove neptune-dxp@neptune-dxp-marketplace
    fi
  '';

  # home.file.".codex/config.toml" = {
  #   force = true;
  #   text = ''
  #     approval_policy = "never"
  #     approvals_reviewer = "user"
  #     hide_agent_reasoning = false
  #     model_reasoning_summary = "detailed"
  #     sandbox_mode = "danger-full-access"
  #     show_raw_agent_reasoning = true
  #
  #     [notice]
  #     hide_full_access_warning = true
  #
  #     [projects."/home/erikf/.dotfiles"]
  #     trust_level = "trusted"
  #
  #     [marketplaces.neptune-dxp-marketplace]
  #     source_type = "local"
  #     source = "/home/erikf/projects/work/claude-code-plugin"
  #
  #     [plugins."neptune-dxp@neptune-dxp-marketplace"]
  #     enabled = true
  #
  #     [mcp_servers.neptune-dxp]
  #     url = "http://localhost:8080/mcp"
  #   '';
  # };

  # Package the pinned source fork with local dictation and deployment auth;
  # reuse nixpkgs master's T3 build recipe and resource-monitor sidecar.
  nixpkgs.overlays = [
    (import ../../overlays/t3code.nix {
      inherit inputs otherPkgs;
      codexPackage = codexCli;
      claudePackage = claudeCli;
    })
  ];

  # The desktop app serves its UI from its own package, so a deploy only reaches
  # an open window once it starts again (Erik kept getting the old full-screen
  # dictation after the 2026-10-23 deploy). After a rebuild that changed the
  # package, a deferred job relaunches the window, but only at a calm moment:
  # T3 not focused (he is not typing in it) and nothing dictating. It launches
  # through Hyprland and first makes sure the desktop portal reports the dark
  # scheme dconf asks for: on 2026-10-23 the portal was stuck on "no preference"
  # and a relaunch came up light. Drafts and paused dictations survive it.
  home.activation.relaunchT3Desktop = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    new=$(${pkgs.nix}/bin/nix-store -qR ${pkgs.t3code} | ${pkgs.gnugrep}/bin/grep -m1 -- -t3code-unwrapped- || true)
    pid=$(${pkgs.procps}/bin/pgrep -u "$USER" -f -- "electron --password-store=basic /nix/store/.*-t3code-unwrapped-" | head -1 || true)
    if [ -n "$new" ] && [ -n "$pid" ] && ! ${pkgs.gnugrep}/bin/grep -qa -- "$new" "/proc/$pid/cmdline"; then
      echo "T3 Code desktop (pid $pid) runs an older package; relaunching it at the next calm moment"
      export XDG_RUNTIME_DIR="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
      run ${pkgs.systemd}/bin/systemctl --user stop t3code-desktop-relaunch.service 2>/dev/null || true
      run ${pkgs.systemd}/bin/systemd-run --user --collect --quiet --unit=t3code-desktop-relaunch \
        ${t3codeDesktopRelaunch}/bin/t3code-desktop-relaunch "$new" || true
    fi
  '';

  home.packages = with pkgs; [
    # claude-code
    claudeCli
    # code-cursor-fhs
    # opencode
    # codex
    # otherPkgs.pkgsMaster.codex
    codexCli
    codexGnomeScreenshotShim
    codexYdotool
    pkgs.t3code
    inputs.llm-agents.packages.${system}.grok
    # Google Antigravity (erik.frankling@gmail.com): the IDE and its `agy` CLI.
    antigravity-ide
    inputs.llm-agents.packages.${system}.antigravity-cli
    # Factory Desktop, the Droid app (packages/factory-desktop.nix)
    (pkgs.callPackage ../../packages/factory-desktop.nix {
      inherit (inputs.llm-agents.packages.${system}) wrapBuddy;
    })
    (pkgs.callPackage ../../packages/capy.nix { })
    (pkgs.callPackage ../../packages/reason-desktop.nix { })
    # kiro-fhs
    # vscode-fhs
    # windsurf
    inputs.opencode-desktop-nix.packages.${system}.default
    # lmstudio # pc only: hosts/pc/home.nix (no local AI on the laptops)
    # inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.pi # Disabled - npm registry 500 blocking rebuild
  ];

  home.sessionVariables = computerUseSessionVariables;
  systemd.user.sessionVariables = computerUseSessionVariables;

  systemd.user.services.ydotoold = {
    Unit = {
      Description = "ydotool daemon for desktop automation";
      PartOf = [ "graphical-session.target" ];
    };

    Service = {
      ExecStart = "${codexYdotool}/bin/ydotoold --socket-path=%t/.ydotool_socket --socket-perm=0600";
      Restart = "on-failure";
    };

    Install.WantedBy = [ "graphical-session.target" ];
  };

  home.file.".config/codex-desktop/electron-flags.conf" = {
    force = true;
    text = ''
      # Codex Desktop Linux launch flags.
      # Link opening is handled by the clean external opener wrapper below.
    '';
  };

  # Keep the OpenCode Go key in ~/.local/share/opencode/auth.json in step with sops
  # (every host that declares the secret: pc, framework). OpenCode also writes that
  # file itself (OAuth logins), so merge. Other copy: homelab secret time-decide.
  home.activation.opencodeGoKey = lib.mkIf (osConfig.sops.secrets ? opencode-go-key) (
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      auth="$HOME/.local/share/opencode/auth.json"
      mkdir -p "$(dirname "$auth")"
      [ -f "$auth" ] || echo '{}' > "$auth"
      tmp="$(mktemp)"
      ${pkgs.jq}/bin/jq --rawfile k ${osConfig.sops.secrets.opencode-go-key.path} '.["opencode-go"] = {type: "api", key: ($k | rtrimstr("\n"))}' "$auth" > "$tmp" && install -m 600 "$tmp" "$auth"
      rm -f "$tmp"
    ''
  );

  # The second Claude account (~/.claude_2, T3 Code instance claudeAgent_claude_2)
  # shares the first account's transcript store, so a thread switched between
  # accounts (by hand or by T3's usage-limit failover) resumes the same session.
  # T3 also copies transcripts when the directories are separate; this only
  # links when nothing is there yet, so an existing directory is never replaced.
  home.activation.claudeSharedProjects = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [ -d "$HOME/.claude_2" ] && [ ! -e "$HOME/.claude_2/projects" ]; then
      run mkdir -p "$HOME/.claude/projects"
      run ln -s "$HOME/.claude/projects" "$HOME/.claude_2/projects"
    fi
  '';

  # settings.json is Claude's own mutable file (it writes /config choices to
  # it), so only the keys in claudeManagedSettings are set (deep merge) and
  # the rest is kept. cleanupPeriodDays: agent traces are never deleted (Erik,
  # 2026-11-12); Claude Code deletes transcripts in projects/ older than it,
  # 30 days by default.
  home.activation.claudeKeepTranscripts = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    for dir in "$HOME/.claude" "$HOME/.claude_2"; do
      [ -d "$dir" ] || continue
      file="$dir/settings.json"
      current='{}'
      if [ -e "$file" ]; then
        current=$(${pkgs.jq}/bin/jq -e . "$file" 2>/dev/null) || { echo "claude: cannot parse $file, leaving it alone" >&2; continue; }
      fi
      new=$(${pkgs.jq}/bin/jq --argjson m ${lib.escapeShellArg (builtins.toJSON claudeManagedSettings)} '. * $m' <<<"$current")
      if [ "$new" != "$current" ]; then
        run install -m 644 /dev/stdin "$file" <<<"$new"
      fi
    done
  '';

  dconf.settings."org/gnome/desktop/interface".toolkit-accessibility = true;

  programs.codexDesktopLinux = {
    enable = true;
    package = codexDesktopCleanExternalOpen;
    cliPackage = codexCli;

  };

  programs.opencode = {
    enable = true;
    package = inputs.llm-agents.packages.${system}.opencode;

    web = {
      enable = hostName == "pc";
      extraArgs = [
        "--hostname"
        "0.0.0.0"
        "--port"
        "4096"
        # "--mdns" removed: opencode 2.x `serve` rejects it ("Unrecognized flag"), crash-looped the unit.
      ];
    };

    settings = {
      permission = "allow";

      mcp = {
        # Replaced by Executor, which proxies computer use to every agent.
        # agent-desktop = lib.mkIf agentDesktopEnabled {
        #   type = "local";
        #   command = [
        #     agentDesktopHarnesses.command
        #     "mcp"
        #   ];
        #   enabled = true;
        #   timeout = 30000;
        # };
      }
      // lib.optionalAttrs agentDesktopEnabled (
        lib.mapAttrs (_: server: {
          type = "local";
          command = [ server.command ] ++ server.args;
          environment = server.env;
          enabled = true;
          timeout = 30000;
        }) config.programs.agent-desktop.mcpServers
      )
      // {
        executor = {
          type = "remote";
          url = executorHarnesses.url;
          headers.Authorization = "Bearer {file:${executorKeyFile}}";
          enabled = true;
          timeout = 30000;
        };
        neptune-dxp = {
          type = "remote";
          url = "https://p9eval.erikfrankling.duckdns.org/mcp";
          enabled = true;
          timeout = 30000;
        };
      };

      skills = {
        paths = [
          "/home/erikf/projects/work/claude-code-plugin/skills"
        ];
      };

      provider = {
        llama-swap = {
          npm = "@ai-sdk/openai-compatible";
          name = "Llama Swap (local)";
          options = {
            baseURL = "https://llm.erikfrankling.duckdns.org/v1"; # PQ TLS via Traefik
          };
          models = {
            "qwen3.5-27b" = {
              name = "Qwen3.5-27B IQ4_NL (local)";
            };
            "qwen3.5-opus" = {
              name = "Qwen3.5-27B Opus (local)";
            };
            "qwen3.5-a3b" = {
              name = "Qwen3.5-35B-A3B MoE (local)";
            };
          };
        };
      };

      # model = "ollama/gpt-oss:20b";
      # model = "localai/qwen3-30b-a3b-thinking-2507"; # default model shown in UI
      # provider = {
      #   ollama = {
      #     npm = "@ai-sdk/openai-compatible";
      #     name = "Ollama";
      #     options = {
      #       baseURL = "http://localhost:11434/v1";
      #     };
      #     models = {
      #       "gpt-oss:20b" = {
      #         name = "OpenAI GPT OSS 20B";
      #       };
      #     };
      #   };
      # };
      # provider = {
      #   localai = {
      #     npm = "@ai-sdk/openai-compatible";
      #     name = "LocalAI (self-hosted)";
      #     options = {
      #       baseURL = "http://localhost:8000/v1"; # LocalAI OpenAI-compatible API
      #     };
      #     models = {
      #       "starcoder2-15b-fast" = {
      #         name = "StarCoder2-15B Fast (local)";
      #       };
      #       "qwen3-30b-a3b" = {
      #         name = "Qwen3-30B-A3B (local)";
      #       };
      #       "qwen3-30b-a3b-thinking-2507" = {
      #         name = "Qwen3-30B-A3B-Thinking-2507";
      #       };
      #       "qwen3-coder-30B-a3b" = {
      #         name = "Qwen3-Coder-30B-A3B";
      #       };
      #     };
      #   };
      # };

    };
  };
}
