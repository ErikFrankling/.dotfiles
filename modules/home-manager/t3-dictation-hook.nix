# While a dictation records in the T3 desktop app, plain Enter anywhere sends
# it (Erik: "I'm never going to be writing while recording"). The app runs
# `t3-dictation-hook recording|stopped` (T3CODE_DICTATION_HOOK,
# overlays/t3code.nix); Enter is plain Enter again the moment it stops.
#
# Recording must leave media playback alone (Erik, 2026-11-07).
{ pkgs, ... }:

let
  unbindEnter = pkgs.writeShellScript "t3-dictation-unbind-enter" ''
    hyprctl=/run/current-system/sw/bin/hyprctl
    "$hyprctl" eval "hl.unbind('Return')" >/dev/null
  '';
in
{
  home.packages = [
    (pkgs.writeShellApplication {
      name = "t3-dictation-hook";
      text = ''
        case "''${1-}" in
          recording)
            /run/current-system/sw/bin/hyprctl eval "hl.bind('Return', hl.dsp.exec_cmd('${pkgs.t3code}/bin/t3 app dictation --send'))" >/dev/null
            ;;
          *)
            ${unbindEnter}
            ;;
        esac
      '';
    })
  ];

  # A safety net: Enter is plain Enter again at login and after a rebuild that
  # changes this, however a recording ended.
  systemd.user.services.t3-dictation-enter-reset = {
    Unit = {
      Description = "Give Enter back if a T3 dictation ended without its hook";
      After = [ "hyprland-session.target" ];
      PartOf = [ "hyprland-session.target" ];
    };
    Service = {
      Type = "oneshot";
      ExecStart = "-${unbindEnter}";
    };
    Install.WantedBy = [ "hyprland-session.target" ];
  };
}
