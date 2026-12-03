{
  config,
  lib,
  otherPkgs,
  ...
}:
{
  # Home VPN client. The Proxmox host runs a Tailscale subnet router that
  # advertises 192.168.50.0/24 (see homelab repo docs/tailscale.md), so joining
  # the tailnet gives the same LAN access the router's OpenVPN used to.
  # Replaces ./openvpn.nix, which is kept as an inactive archive. Tailscale's
  # WireGuard MTU is already 1280, so openvpn.nix's mssfix workaround for WARP
  # full-tunnel overlap has no equivalent here.
  services.tailscale = {
    enable = true;
    # From nixpkgs_unstable, not nixpkgs: tailscaled listens on the internet
    # (UDP 41641) and must not wait out a nixpkgs hold. The nightly flake
    # update moves it; Tailscale's own auto-update cannot replace a Nix
    # store binary.
    #
    # 1.106.3 (2026-12-02) adds ML-KEM-768 to the WireGuard handshake
    # (Noise_IKhfs+psk2, tailscale/wireguard-go), on by itself between peers
    # that both run 1.106+ (ipn/ipnlocal peerUsesHybridHandshakes: peer cap
    # >= 152). Until nixpkgs has it (NixOS/nixpkgs#596873), it is built from
    # that PR's hashes; the override drops out once unstable catches up.
    package =
      let
        upstream = otherPkgs.pkgsUnstable.tailscale;
      in
      if lib.versionAtLeast upstream.version "1.106.3" then
        upstream
      else
        upstream.overrideAttrs (
          finalAttrs: _: {
            version = "1.106.3";
            src = upstream.src.override {
              tag = "v${finalAttrs.version}";
              hash = "sha256-xdNOzdp+ZI4y2zL4nYnvccFxq/cchQ+S3AG3Qwyf2/w=";
            };
            # Both patches are in 1.106.
            patches = [ ];
            vendorHash = "sha256-OtxkMh/cpH2wN0+yThIRCVgtTwzK7rCqDl0LDgrVEYg=";
          }
        );
    # An OAuth client secret (tskey-client-...) used as the pre-auth key, so
    # enrollment needs no browser login. Unlike normal auth keys (90-day max),
    # OAuth client secrets NEVER expire, and the tag they enroll with disables
    # node-key expiry automatically -- set up the secret once and both fresh
    # installs and enrolled machines work forever. Read by
    # tailscaled-autoconnect.service only when the backend needs login; on a
    # logged-in node the file is never opened. Create once in the admin
    # console (see homelab repo docs/tailscale.md): a `tag:client` tagOwners
    # entry, then an OAuth client with the auth_keys scope and tag:client.
    authKeyFile = config.sops.secrets.tailscale-authkey.path;
    # OAuth-based enrollment is unapproved by default; preauthorize it.
    authKeyParameters.preauthorized = true;
    # OAuth-enrolled nodes are EPHEMERAL by default (auto-removed from the
    # tailnet after going offline) -- kb/1215. These are permanent machines.
    authKeyParameters.ephemeral = false;
    # Applied only to the initial `tailscale up`; frozen into
    # /var/lib/tailscale afterwards and never re-applied to enrolled nodes.
    # --advertise-tags is mandatory when the auth key is an OAuth secret.
    extraUpFlags = [
      "--accept-routes"
      "--advertise-tags=tag:client"
    ];
    # Re-asserted via `tailscale set` (tailscaled-set.service) on every boot
    # and whenever the flags change, correcting manual drift. This, not
    # extraUpFlags, is the authoritative home of --accept-routes; Linux
    # ignores advertised subnet routes without it.
    extraSetFlags = [ "--accept-routes" ];
    # Sole effect of "client": networking.firewall.checkReversePath =
    # "loose", so subnet-routed replies are not dropped by strict rpfilter.
    # ("server"/"both" would pointlessly enable IP forwarding here.)
    useRoutingFeatures = "client";
  };

  # systemd-resolved is the DNS manager tailscaled talks to over D-Bus instead
  # of rewriting /etc/resolv.conf; it is enabled for every host in
  # ../nixos/default.nix, because Tailscale is not the only daemon that races
  # for that file.

  # Each importing host must carry a `tailscale-authkey` entry in its default
  # sops file, i.e.:  sops hosts/<host>/secrets/secrets.yaml
  #   tailscale-authkey: tskey-auth-...
  # Rebuilds fail at activation until the entry exists.
  sops.secrets.tailscale-authkey = { };
}
