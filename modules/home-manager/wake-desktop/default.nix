# PC desktop app for the wake-up alarm (homelab repo, docs/wake.md).
#
# Math answers are locked to this PC (X-Wake-Desktop-Token from sops secret
# wake-desktop-token) so Erik has to walk out of bed to his PC to turn off the
# alarm or answer check-ins. Settings, everyday lights, and emergency off (for
# meetings) stay available on https://wake.erikfrankling.duckdns.org.
{
  pkgs,
  osConfig,
  ...
}:

let
  tokenPath = osConfig.sops.secrets.wake-desktop-token.path;
  wakeUrl = "https://wake.erikfrankling.duckdns.org";

  wakeAlarm = pkgs.writeShellApplication {
    name = "wake-alarm";
    runtimeInputs = [ pkgs.electron ];
    text = ''
      # Parent Electron apps (e.g. T3 Code / VS Code terminals) may export this,
      # which forces Electron into plain Node mode and rejects Chromium flags.
      unset ELECTRON_RUN_AS_NODE
      export WAKE_URL="''${WAKE_URL:-${wakeUrl}}"
      export WAKE_TOKEN_FILE="''${WAKE_TOKEN_FILE:-${tokenPath}}"
      exec electron \
        --ozone-platform-hint=auto \
        --enable-features=WaylandWindowDecorations \
        --force-renderer-accessibility \
        ${./app} \
        "$@"
    '';
  };

  # Auto-opens the desktop app when a real alarm rings or a check-in starts,
  # so the math prompt is waiting on screen when Erik walks over to his PC.
  # Ignores test runs so tests never pop up on Erik's monitor.
  wakeAlarmWatcher = pkgs.writeShellApplication {
    name = "wake-alarm-watcher";
    runtimeInputs = [
      pkgs.curl
      pkgs.jq
      wakeAlarm
    ];
    text = ''
      last_spell=""
      while true; do
        json=$(curl -fsS --max-time 5 "${wakeUrl}/api/state" 2>/dev/null || true)
        if [ -n "$json" ]; then
          spell=$(printf '%s' "$json" | jq -r '
            if .run and (.run.test | not) and (.run.phase == "ringing" or .run.phase == "checkin")
            then "\(.run.startedAt):\(.run.phase):\(.run.done):\(.run.deadlineAt // "")"
            else ""
            end
          ' 2>/dev/null || true)
          if [ -n "$spell" ] && [ "$spell" != "$last_spell" ]; then
            last_spell="$spell"
            wake-alarm >/dev/null 2>&1 &
          elif [ -z "$spell" ]; then
            last_spell=""
          fi
        fi
        sleep 5
      done
    '';
  };
in
{
  home.packages = [ wakeAlarm ];

  xdg.desktopEntries.wake-alarm = {
    name = "Wake-up Alarm";
    genericName = "Alarm Clock";
    comment = "Solve the morning math challenge to stop the wake-up alarm";
    exec = "wake-alarm";
    icon = "alarm-symbolic";
    terminal = false;
    categories = [ "Utility" ];
    settings = {
      StartupWMClass = "wake-alarm";
    };
  };

  systemd.user.services.wake-alarm-watcher = {
    Unit = {
      Description = "Open the Wake-up Alarm desktop app when a real alarm rings";
      After = [ "hyprland-session.target" ];
      PartOf = [ "hyprland-session.target" ];
    };
    Service = {
      ExecStart = "${wakeAlarmWatcher}/bin/wake-alarm-watcher";
      Restart = "always";
      RestartSec = 5;
    };
    Install.WantedBy = [ "hyprland-session.target" ];
  };
}
