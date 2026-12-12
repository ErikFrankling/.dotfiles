# Two tailnets on the work laptop (Erik, 2026-11-12).
#
# Host: Ablo's tailnet, through the ordinary services.tailscale. It owns DNS,
# so every lookup on the laptop goes to the resolver Ablo sets in its tailnet
# (the DNS blocking Ablo uses for SOC 2). Signed in once by hand as
# erik@abloatai.com with `sudo tailscale login`, which adds an Ablo profile
# next to the old home one (`tailscale switch --list`).
#
# Network namespace "home": Erik's own tailnet, a second tailscaled that
# cannot touch the host's routes, firewall chains or DNS. Two tailscaled in
# one namespace share routing table 52, the ts-* chains and 100.100.100.100,
# and the DNS of one leaks into the other (madflex.de/tailscale-two-tailnets).
# The host reaches the home LAN (192.168.50.0/24: Nix cache, logs, Grafana)
# over a veth pair into the namespace; the names are public DNS records, so
# no home resolver is needed. The phone reaches T3 Code over the Ablo tailnet
# (samsung-ablo:3773), restricted by host firewall to Erik's phone only.
#
# Every agent on this laptop gets its model tokens from cliproxy on the home
# LAN. Never stop or log out a tailscaled here before the other path to
# 192.168.50.0/24 is up and cliproxy answers through it.
#
#   tailscale status                                   Ablo
#   tailscale --socket=/run/tailscale-home/tailscaled.sock status   home
{
  config,
  lib,
  pkgs,
  ...
}:
let
  tailscale = config.services.tailscale.package;
  socket = "/run/tailscale-home/tailscaled.sock";
  hostAddr = "10.200.0.1";
  nsAddr = "10.200.0.2";
  homeLan = "192.168.50.0/24";
  t3Port = 3773;
  # Ablo tailnet addresses (fixed per node in tailscale status):
  # samsung-ablo (this laptop) and pixel-10-pro (Erik's phone).
  workSelfV4 = "100.114.225.59";
  workSelfV6 = "fd7a:115c:a1e0::ac46:e13c";
  workPhoneV4 = "100.83.74.53";
  workPhoneV6 = "fd7a:115c:a1e0::e246:4a36";
in
{
  # The shared module enrolls with the home tailnet's key (tailscale.nix);
  # that key now belongs to the namespaced daemon below.
  services.tailscale.authKeyFile = lib.mkForce null;

  systemd.services.netns-home = {
    description = "Network namespace for the home tailnet";
    wantedBy = [ "multi-user.target" ];
    after = [ "network-pre.target" ];
    path = [
      pkgs.iproute2
      pkgs.iptables
      pkgs.procps
    ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      ip netns del home 2> /dev/null || true
      ip netns add home
      ip link add veth-home type veth peer name veth0 netns home
      ip addr add ${hostAddr}/30 dev veth-home
      ip link set veth-home up
      ip -n home addr add ${nsAddr}/30 dev veth0
      ip -n home link set lo up
      ip -n home link set veth0 up
      ip -n home route add default via ${hostAddr}

      # The namespace reaches the internet (control plane, peers) through
      # the host.
      iptables -t nat -C POSTROUTING -s ${nsAddr} ! -o veth-home -j MASQUERADE 2> /dev/null \
        || iptables -t nat -A POSTROUTING -s ${nsAddr} ! -o veth-home -j MASQUERADE

      # Host traffic for the home LAN leaves the namespace as the tailnet
      # node. On the home Wi-Fi the directly connected route (metric 600)
      # wins over this one.
      ip netns exec home sysctl -qw net.ipv4.ip_forward=1
      ip netns exec home iptables -t nat -A POSTROUTING -s ${hostAddr} -o tailscale0 -j MASQUERADE
      # tailscale0 carries 1280-byte packets, the veth 1500: without this the
      # host's full-size TCP segments to the home LAN are lost (TLS hangs).
      ip netns exec home iptables -t mangle -A FORWARD -o tailscale0 -p tcp \
        --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu
      ip netns exec home iptables -t mangle -A FORWARD -i tailscale0 -p tcp \
        --tcp-flags SYN,RST SYN -j TCPMSS --set-mss 1240
      ip route add ${homeLan} via ${nsAddr} metric 5000
    '';
    preStop = ''
      iptables -t nat -D POSTROUTING -s ${nsAddr} ! -o veth-home -j MASQUERADE || true
      ip netns del home || true
    '';
  };

  # The namespaced daemon resolves through the host's resolver, so its
  # lookups go to Ablo's DNS as well.
  services.resolved.settings.Resolve.DNSStubListenerExtra = hostAddr;
  environment.etc."netns/home/resolv.conf".text = "nameserver ${hostAddr}\n";
  networking.firewall.interfaces.veth-home = {
    allowedTCPPorts = [ 53 ];
    allowedUDPPorts = [ 53 ];
  };

  systemd.services.tailscaled-home = {
    description = "Tailscale node agent (home tailnet, own network namespace)";
    wantedBy = [ "multi-user.target" ];
    after = [
      "netns-home.service"
      "network-online.target"
      "systemd-resolved.service"
    ];
    wants = [ "network-online.target" ];
    bindsTo = [ "netns-home.service" ];
    path = [
      pkgs.iproute2
      pkgs.iptables
      pkgs.procps
      pkgs.kmod
    ];
    # Like the upstream unit: a switch must not take the tailnet down.
    stopIfChanged = false;
    serviceConfig = {
      Type = "notify";
      NetworkNamespacePath = "/run/netns/home";
      BindReadOnlyPaths = "/etc/netns/home/resolv.conf:/etc/resolv.conf";
      # Without the system bus it cannot ask the host's systemd-resolved or
      # NetworkManager to change DNS.
      InaccessiblePaths = "/run/dbus";
      ExecStart = "${tailscale}/bin/tailscaled --statedir=/var/lib/tailscale-home --socket=${socket} --tun=tailscale0";
      Restart = "on-failure";
      RuntimeDirectory = "tailscale-home";
      RuntimeDirectoryMode = "0755";
      StateDirectory = "tailscale-home";
      StateDirectoryMode = "0700";
      CacheDirectory = "tailscale-home";
      CacheDirectoryMode = "0750";
    };
  };

  # Enrolls a node of its own (samsung-ablo-home) with the home tailnet's key
  # on the first start, and re-asserts the settings on every start.
  systemd.services.tailscaled-home-up = {
    description = "Home tailnet login and settings";
    wantedBy = [ "tailscaled-home.service" ];
    after = [ "tailscaled-home.service" ];
    partOf = [ "tailscaled-home.service" ];
    path = [
      tailscale
      pkgs.jq
      pkgs.coreutils
    ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      ts() { tailscale --socket=${socket} "$@"; }
      state=NoState
      for _ in $(seq 60); do
        state=$(ts status --json --peers=false | jq -r .BackendState) || state=NoState
        case $state in NoState | Starting) sleep 1 ;; *) break ;; esac
      done
      if [ "$state" = NeedsLogin ]; then
        ts up --auth-key "$(cat ${config.sops.secrets.tailscale-authkey.path})?preauthorized=true&ephemeral=false" \
          --advertise-tags=tag:client --hostname=${config.networking.hostName}-home \
          --accept-routes --accept-dns=false
      else
        ts set --accept-routes --accept-dns=false
      fi
    '';
  };

  # T3 Code for Erik's phone on the Ablo tailnet (2026-11-25). T3 itself
  # listens on 127.0.0.1:3773 only; this proxy exposes it on samsung-ablo's
  # work-tailnet addresses instead of `tailscale serve` (which terminates in
  # userspace and cannot be filtered per-peer by host iptables).
  systemd.sockets.t3code-work-proxy = {
    wantedBy = [ "sockets.target" ];
    listenStreams = [
      "${workSelfV4}:${toString t3Port}"
      "[${workSelfV6}]:${toString t3Port}"
    ];
    socketConfig.FreeBind = true;
  };
  systemd.services.t3code-work-proxy = {
    description = "T3 Code for Erik's phone on the Ablo tailnet";
    serviceConfig.ExecStart = "${config.systemd.package}/lib/systemd/systemd-socket-proxyd 127.0.0.1:${toString t3Port}";
  };

  # T3 Code on the home tailnet over HTTPS (2026-12-03), for the pc's linked
  # environment: https://samsung-ablo-home.tail017bd6.ts.net (port 443).
  # `tailscale serve` in the namespaced daemon terminates TLS with the node's
  # Let's Encrypt certificate (needs "HTTPS Certificates" on in the home
  # tailnet's admin console, DNS page). The namespace has its own loopback,
  # so it reaches T3 through a root-only Unix socket on the host instead of a
  # TCP port. Before this, the pc linked it as plain
  # http://samsung-ablo-home...:3773; the pc is no tailnet node, so that hop
  # crossed the home LAN from proxmox unencrypted.
  systemd.sockets.t3code-home-proxy = {
    wantedBy = [ "sockets.target" ];
    listenStreams = [ "/run/t3code-home.sock" ];
    socketConfig.SocketMode = "0600";
  };
  systemd.services.t3code-home-proxy = {
    description = "T3 Code for tailscale serve on the home tailnet";
    serviceConfig.ExecStart = "${config.systemd.package}/lib/systemd/systemd-socket-proxyd 127.0.0.1:${toString t3Port}";
  };
  systemd.services.tailscaled-home-serve = {
    description = "Home tailnet: serve T3 Code over HTTPS";
    wantedBy = [ "tailscaled-home-up.service" ];
    after = [ "tailscaled-home-up.service" ];
    partOf = [ "tailscaled-home.service" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      # Tailscale waits for web approval if Serve is disabled on the tailnet.
      TimeoutStartSec = "30s";
    };
    # Idempotent; the config persists in tailscaled-home's state.
    script = ''
      ${tailscale}/bin/tailscale --socket=${socket} serve --bg --yes --https=443 unix:/run/t3code-home.sock
    '';
  };

  # Ablo's tailnet PacketFilter allows all teammates' devices to reach every
  # port on samsung-ablo, and tailscaled's ts-input chain accepts all
  # tailscale0 traffic ahead of nixos-fw. Filter in mangle PREROUTING (which
  # tailscaled never touches) so only Erik's phone can reach TCP 3773 over
  # tailscale0; Tailscale binds each IP to the peer's WireGuard key.
  # Delete-before-add keeps firewall reloads idempotent (mangle is not flushed).
  networking.firewall.extraCommands = ''
    iptables -t mangle -D PREROUTING -i tailscale0 -p tcp --dport ${toString t3Port} ! -s ${workPhoneV4} -j DROP 2>/dev/null || true
    iptables -t mangle -A PREROUTING -i tailscale0 -p tcp --dport ${toString t3Port} ! -s ${workPhoneV4} -j DROP
    ip6tables -t mangle -D PREROUTING -i tailscale0 -p tcp --dport ${toString t3Port} ! -s ${workPhoneV6} -j DROP 2>/dev/null || true
    ip6tables -t mangle -A PREROUTING -i tailscale0 -p tcp --dport ${toString t3Port} ! -s ${workPhoneV6} -j DROP
  '';
  networking.firewall.extraStopCommands = ''
    iptables -t mangle -D PREROUTING -i tailscale0 -p tcp --dport ${toString t3Port} ! -s ${workPhoneV4} -j DROP 2>/dev/null || true
    ip6tables -t mangle -D PREROUTING -i tailscale0 -p tcp --dport ${toString t3Port} ! -s ${workPhoneV6} -j DROP 2>/dev/null || true
  '';
}
