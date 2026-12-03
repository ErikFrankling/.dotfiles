# The wake-up alarm's speaker (homelab repo, docs/wake.md): Erik's JBL Clip 3
# over Bluetooth from this PC (Erik, 2026-12-03: "It's a bluetooth JBL
# speaker", "The pc can connect to it").
#
# - go-librespot is a Spotify Connect speaker named "Wake alarm" that plays
#   on the JBL. The wake service on the homelab drives its HTTP API (:3678):
#   play the song, repeat it, full volume. It logs in once when Erik picks
#   "Wake alarm" as the speaker in the Spotify app (zeroconf, :3679); the
#   login is kept in ~/.config/go-librespot/state.json. (It was signed in
#   through the browser login instead: credentials below.)
# - wake-speaker-keepalive keeps the JBL usable all night. The Clip 3 turns
#   itself off after 10-20 minutes without sound and that can't be switched
#   off, so it gets a 25 Hz tone at -30 dB (too low for that speaker to play
#   audibly) without a break; and Bluetooth is unblocked, powered and
#   reconnected when it drops. No upstream tool does this, hence the loop.
{ pkgs, ... }:

let
  jbl = "30:C0:1B:89:A3:7C";
  sink = "bluez_output.30_C0_1B_89_A3_7C.1";

  tone = pkgs.runCommand "wake-speaker-tone.wav" { nativeBuildInputs = [ pkgs.ffmpeg-headless ]; } ''
    ffmpeg -loglevel error -f lavfi -i "sine=frequency=25:sample_rate=44100:duration=60" \
      -af volume=-30dB -ac 1 $out.wav
    mv $out.wav $out
  '';

  keepalive = pkgs.writeShellApplication {
    name = "wake-speaker-keepalive";
    runtimeInputs = [
      pkgs.bluez
      pkgs.pipewire
      pkgs.pulseaudio # pactl: set the JBL sink volume by name
      pkgs.util-linux # rfkill
      pkgs.coreutils
      pkgs.gnugrep
    ];
    text = ''
      while true; do
        if bluetoothctl info ${jbl} | grep -q "Connected: yes"; then
          # Full volume on the PC side; the alarm sets the song's own volume.
          pactl set-sink-volume ${sink} 100% || true
          pactl set-sink-mute ${sink} 0 || true
          # Plays on the JBL only; never falls back to the PC's own output.
          pw-play --target ${sink} -P '{ node.dont-fallback = true node.dont-reconnect = true }' ${tone} || sleep 5
        else
          rfkill unblock bluetooth || true
          bluetoothctl power on >/dev/null || true
          timeout 20 bluetoothctl connect ${jbl} >/dev/null || true
          sleep 15
        fi
      done
    '';
  };

  config = (pkgs.formats.yaml { }).generate "go-librespot.yml" {
    device_name = "Wake alarm";
    device_type = "speaker";
    audio_backend = "pulseaudio";
    audio_device = sink;
    normalisation_disabled = true; # as loud as the track is
    mpris_enabled = false; # not one of Erik's media players
    zeroconf_enabled = true;
    zeroconf_port = 3679;
    # Only the home network: advertising the Docker and VM bridges too made
    # phones try addresses they cannot reach.
    zeroconf_interfaces_to_advertise = [ "eno1" ];
    # Signed in once in a browser (the Spotify login page, then a redirect to
    # localhost:3680); the login is kept in state.json and reused after
    # restarts. Zeroconf stays on so it still shows up in the Spotify app.
    credentials = {
      type = "interactive";
      interactive.callback_port = 3680;
    };
    server = {
      enabled = true;
      address = "0.0.0.0"; # the firewall lets only the homelab in (hosts/pc/configuration.nix)
      port = 3678;
    };
  };
in
{
  xdg.configFile."go-librespot/config.yml".source = config;

  systemd.user.services.go-librespot = {
    Unit = {
      Description = "Spotify Connect speaker for the wake-up alarm (JBL)";
      After = [ "pipewire-pulse.service" ];
      X-Restart-Triggers = [ "${config}" ];
    };
    Service = {
      ExecStart = "${pkgs.go-librespot}/bin/go-librespot";
      Restart = "always";
      RestartSec = 5;
    };
    Install.WantedBy = [ "default.target" ];
  };

  systemd.user.services.wake-speaker-keepalive = {
    Unit = {
      Description = "Keep the wake-up alarm's JBL connected and awake";
      After = [ "pipewire.service" ];
    };
    Service = {
      ExecStart = "${keepalive}/bin/wake-speaker-keepalive";
      Restart = "always";
      RestartSec = 5;
    };
    Install.WantedBy = [ "default.target" ];
  };
}
