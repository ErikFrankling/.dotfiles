# t3-dictation-hook: the T3 desktop app runs it (T3CODE_DICTATION_HOOK,
# overlays/t3code.nix) with `recording` / `stopped` while any dictation
# records: plain Enter anywhere sends it (Erik: "I'm never going to be writing
# while recording"). Enter is plain Enter again the moment it stops.
#
# Recording must leave media playback alone (Erik, 2026-11-07).
{ pkgs, ... }:

let
  unbindEnter = pkgs.writeShellScript "t3-dictation-unbind-enter" ''
    /run/current-system/sw/bin/hyprctl eval "hl.unbind('Return')" >/dev/null
  '';

  dictationHook = pkgs.writeShellApplication {
    name = "t3-dictation-hook";
    text = ''
      hyprctl=/run/current-system/sw/bin/hyprctl
      state=$HOME/.local/state/t3-dictation-hook
      # Proof without watchers: when it fired and whether T3 had focus
      # (window class only; never titles).
      class=$("$hyprctl" activewindow -j 2>/dev/null | ${pkgs.jq}/bin/jq -r '.class // "none"' || echo unknown)
      mkdir -p "$state"
      echo "$(date +%FT%T) ''${1-} focus=$class" >> "$state/dictation-hook.log"
      case "''${1-}" in
        recording)
          "$hyprctl" eval "hl.bind('Return', hl.dsp.exec_cmd('${pkgs.t3code}/bin/t3 app dictation --send'))" >/dev/null
          ;;
        *)
          ${unbindEnter}
          ;;
      esac
    '';
  };
in
{
  home.packages = [ dictationHook ];

  # Safety net: Enter is plain Enter again at every session start, however a
  # recording ended (the app crashed or quit while recording).
  systemd.user.services.t3-dictation-unbind-enter = {
    Unit = {
      Description = "Give plain Enter back after a T3 dictation";
      After = [ "hyprland-session.target" ];
      PartOf = [ "hyprland-session.target" ];
    };
    Service = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "-${unbindEnter}";
      ExecStop = "-${unbindEnter}";
    };
    Install.WantedBy = [ "hyprland-session.target" ];
  };
}
