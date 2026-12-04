# The wake-up alarm's speaker (homelab repo, docs/wake.md): Erik's JBL Clip 3
# over Bluetooth from this PC (Erik, 2026-12-03: "It's a bluetooth JBL
# speaker", "The pc can connect to it").
#
# - MPD plays the alarm sound (see services.mpd below): the beep from the
#   homelab, or a song file in ~/.local/share/wake-alarm.
# - go-librespot (off, see below) was a Spotify Connect speaker named "Wake alarm" that plays
#   on the JBL. The wake service on the homelab drives its HTTP API (:3678):
#   play the song, repeat it, full volume. It logs in once when Erik picks
#   "Wake alarm" as the speaker in the Spotify app (zeroconf, :3679); the
#   login is kept in ~/.config/go-librespot/state.json. (It was signed in
#   with a spotify.com/pair code instead: credentials below.)
# - wake-speaker-keepalive keeps the JBL usable all night. The Clip 3 turns
#   itself off after 10-20 minutes without sound and that can't be switched
#   off, so it gets a 25 Hz tone at -30 dB (too low for that speaker to play
#   audibly) without a break; and Bluetooth is unblocked, powered and
#   reconnected when it drops. No upstream tool does this, hence the loop.
{ config, pkgs, ... }:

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
      pkgs.pulseaudio # pactl: unmute the JBL sink by name
      pkgs.util-linux # rfkill
      pkgs.coreutils
      pkgs.gnugrep
    ];
    text = ''
      while true; do
        if bluetoothctl info ${jbl} | grep -q "Connected: yes"; then
          # Not muted. The volume is left alone (Erik, 2026-12-04: forcing it to
          # 100% made the alarm so loud the neighbours would mind): the JBL's
          # own buttons set the loudest it gets, the alarm's Volume setting
          # the share of that.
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

  librespotConfig = (pkgs.formats.yaml { }).generate "go-librespot.yml" {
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
    # Signed in once with a code entered at spotify.com/pair on Erik's phone
    # (the journal shows the code); the login is kept in state.json and reused
    # after restarts. Zeroconf stays on so it still shows up in the Spotify app.
    credentials.type = "device_auth";
    server = {
      enabled = true;
      address = "0.0.0.0"; # the firewall lets only the homelab in (hosts/pc/configuration.nix)
      port = 3678;
    };
  };
in
{
  xdg.configFile."go-librespot/config.yml".source = librespotConfig;

  # Off since 2026-12-04: it signed in, but Spotify refused every track
  # ("refused the audio key", code 1: no Premium, or Spotify blocking
  # third-party players), so the alarm plays a sound file through MPD below.
  # systemd.user.services.go-librespot = {
  #   Unit = {
  #     Description = "Spotify Connect speaker for the wake-up alarm (JBL)";
  #     After = [ "pipewire-pulse.service" ];
  #     X-Restart-Triggers = [ "${librespotConfig}" ];
  #   };
  #   Service = {
  #     ExecStart = "${pkgs.go-librespot}/bin/go-librespot";
  #     Restart = "always";
  #     RestartSec = 5;
  #   };
  #   Install.WantedBy = [ "default.target" ];
  # };

  # MPD plays the alarm sound on the JBL. Home Assistant's MPD integration
  # makes it a media player (media_player.wake_jbl), so the wake service
  # drives it like any speaker: play the sound URL from the homelab, repeat
  # one, volume (MPD's own software mixer; the JBL sink stays at 100%).
  # No auth in MPD, so the firewall lets only the homelab in
  # (hosts/pc/configuration.nix).
  services.mpd = {
    enable = true;
    # Alarm songs Erik picks (2026-12-04: "Wake Me Up", downloaded for his own
    # use): the wake service's sound setting names a file here, and it never
    # leaves the PC. Not in this repo (public).
    musicDirectory = "${config.xdg.dataHome}/wake-alarm";
    network.listenAddress = "any";
    network.port = 6600;
    extraConfig = ''
      auto_update "yes"

      audio_output {
        type        "pulse"
        name        "JBL"
        sink        "${sink}"
        mixer_type  "software"
      }
    '';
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
