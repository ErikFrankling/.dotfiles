# T3 Code server for work: agents working on Ablo code run here, never on the
# pc (SOC 2). Home Manager's own module runs `t3 serve` as a user service on
# 127.0.0.1:3773 with the same state as the desktop app (~/.t3). The app also
# lists the pc's server (modules/home-manager/t3code-connection.nix), for
# dotfiles and homelab work, and the pc's server links to this one.
#
# One-time, in the app: Settings > Environments > turn off "Local
# environment" (the app's built-in server, which dies with the window), then
# `t3 pair` and open the pairing link to add this server.
{
  config,
  lib,
  pkgs,
  ...
}:
{
  # Home Manager exposes server/client settings, but not Electron's
  # desktop-settings.json. Merge this upstream setting, preserving the
  # app's other preferences; its own server already owns the data directory.
  home.activation.t3codeRemoteDesktop = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    file="$HOME/.t3/userdata/desktop-settings.json"
    if [ -e "$file" ]; then
      run ${pkgs.jq}/bin/jq '.localEnvironmentEnabled = false' "$file" > "$file.tmp"
    else
      run mkdir -p "$(dirname "$file")"
      printf '%s\n' '{"localEnvironmentEnabled":false}' > "$file.tmp"
    fi
    run mv "$file.tmp" "$file"
  '';

  # Antigravity (Google's ACP agent, erik.frankling@gmail.com) is a built-in T3
  # provider that starts off. settings.json is the server's own state, so only
  # set this instance; the server watches the file. It runs the `agy` CLI from
  # modules/home-manager/ai.nix (the server's PATH lacks ~/.nix-profile/bin);
  # sign it in from Settings > Providers (as on the pc, hosts/pc/home.nix).
  home.activation.t3codeAntigravity = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    file="$HOME/.t3/userdata/settings.json"
    if [ -e "$file" ] && ${pkgs.jq}/bin/jq -e . "$file" >/dev/null 2>&1 && ! ${pkgs.jq}/bin/jq -e '.providerInstances.antigravity.enabled == true and .providerInstances.antigravity.config.binaryPath == "~/.nix-profile/bin/agy"' "$file" >/dev/null 2>&1; then
      run ${pkgs.jq}/bin/jq '.providerInstances.antigravity.driver = "antigravity" | .providerInstances.antigravity.enabled = true | .providerInstances.antigravity.config.binaryPath = "~/.nix-profile/bin/agy"' "$file" > "$file.tmp"
      run mv "$file.tmp" "$file"
    fi
  '';

  programs.t3code = {
    enable = true;
    server.enable = true;
    # The pc's server links to this one (Erik, 2026-11-13) at
    # https://samsung-ablo-home.tail017bd6.ts.net (tailscale serve,
    # tailnets.nix; until 2026-12-03 plain http on :3773), and this one links
    # to the pc at https://t3code.erikfrankling.duckdns.org (Traefik; the
    # pc's :3773 only accepts the homelab and loopback since 2026-12-03).
    # New threads still never land on another machine on their own.
    # Until 2026-11-13: userSettings.linkedEnvironmentsEnabled = false;
    userSettings.linkedEnvironmentsEnabled = true;
    # The server outlives Home Manager switches, so resolve Codex through the live profile.
    userSettings.providerInstances.codex = {
      driver = "codex";
      config = {
        binaryPath = "${config.home.homeDirectory}/.nix-profile/bin/codex";
        # Codex 0.177.2 adds this model to its built-in catalog.
        customModels = [
          {
            slug = "gpt-6.3-astra";
            name = "GPT-6.3 Astra";
          }
        ];
      };
    };
    clientSettings.loadBalancingEnabled = false;
  };

  systemd.user.services.t3code = {
    # A restart kills running agents, so the 06:00 auto-update leaves it be;
    # a new build starts with the next login.
    Unit.X-SwitchMethod = "keep-old";
    # 78: the app's built-in server still owns ~/.t3 (see above). Wait for
    # that instead of restarting in a loop.
    Service.RestartPreventExitStatus = 78;
  };
}
