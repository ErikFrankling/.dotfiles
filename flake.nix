{
  description = "Nixos config flake";

  inputs = {
    t3code-src = {
      url = "github:ErikFrankling/t3code/erik/main";
      flake = false;
    };
    # nixpkgs.url = "github:nixos/nixpkgs/master";
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    # nixpkgs.url = "github:nixos/nixpkgs?rev=77b584d61ff80b4cef9245829a6f1dfad5afdfa3";
    # nixpkgs.url = "git+ssh://git@github.com/nixos/nixpkgs?ref=nixos-unstable&shallow=1";
    # nixpkgs.url = "git+ssh://git@github.com/NixOS/nixpkgs?ref=nixos-unstable";
    # nixpkgs.url = "git+ssh://git@github.com/NixOS/nixpkgs/refs/tags/nixos-unstable";
    # nixpkgs.url = "git+ssh://git@github.com/NixOS/nixpkgs.git";
    # nixpkgs.url = "github:nixos/nixpkgs/release-25.05";
    # nixpkgs.url = "github:nixos/nixpkgs/release-24.11";
    # nixpkgs.url = "git+ssh://git@github.com/NixOS/nixpkgs.git?ref=refs/heads/nixos-unstable";
    #nixpkgs.url = "git+ssh://git@github.com/NixOS/nixpkgs.git";

    # nixpkgs = {
    #   type = "git+ssh";
    #   owner = "NixOS";
    #   repo = "nixpkgs";
    #   # ref = "nixos-unstable";
    # };

    nixpkgs_master.url = "github:nixos/nixpkgs/master";

    # Same channel as nixpkgs, but its own lock entry: holding nixpkgs back
    # (git checkout HEAD~1 -- flake.lock for one input) leaves this one
    # current. Network-facing daemons (Tailscale) come from here so a hold
    # for an unrelated build failure never holds back their security fixes.
    nixpkgs_unstable.url = "github:nixos/nixpkgs/nixos-unstable";

    nixpkgs_stable.url = "github:nixos/nixpkgs/release-25.05";

    flake-utils.url = "github:numtide/flake-utils";

    nixvim.url = "github:nix-community/nixvim";
    nixvim.inputs.nixpkgs.follows = "nixpkgs";

    home-manager.url = "github:nix-community/home-manager";
    # home-manager.url = "github:nix-community/home-manager/release-24.11";
    # home-manager.url = "github:nix-community/home-manager/release-25.05";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    # hyprland.url = "github:hyprwm/Hyprland";
    # hyprland.inputs.nixpkgs.follows = "nixpkgs";

    sops-nix.url = "github:Mic92/sops-nix";
    sops-nix.inputs.nixpkgs.follows = "nixpkgs";

    xremap-flake.url = "github:xremap/nix-flake";
    xremap-flake.inputs.nixpkgs.follows = "nixpkgs";

    nix-matlab.url = "gitlab:doronbehar/nix-matlab";
    nix-matlab.inputs.nixpkgs.follows = "nixpkgs";

    # Cua Driver: computer-use driver (accessibility trees, window capture,
    # element actions) for agents on the agent monitor. Pinned to a release tag,
    # not updated daily: every agent's computer use runs on it. Look again when
    # it misbehaves or a nixpkgs update breaks it.
    # Keep it at v0.35.0 or later: older builds open a private AT-SPI socket to
    # every accessible app, and each session leaks 3 pidfds into those apps.
    cua.url = "github:trycua/cua/cua-driver-rs-v0.38.0";
    # nix-update-doctor: 2026-11-09 nixpkgs f4a03c0's cargo hook exports
    # ZSTD_SYS_USE_PKG_CONFIG, and cua-driver (zstd-sys) does not list zstd or
    # pkg-config, so it fails under our nixpkgs: it uses its own pin instead.
    # cua.inputs.nixpkgs.follows = "nixpkgs";

    time.url = "github:ErikFrankling/time";
    time.inputs.nixpkgs.follows = "nixpkgs";

    nvim.url = "github:ErikFrankling/nvim";
    # nvim.url = "git+ssh://git@github.com/ErikFrankling/nvim.git";
    # nvim.inputs.nixpkgs.follows = "nixpkgs";

    ags.url = "github:Aylur/ags";
    ags.inputs.nixpkgs.follows = "nixpkgs";

    nixos-wsl.url = "github:nix-community/NixOS-WSL/main";
    nixos-wsl.inputs.nixpkgs.follows = "nixpkgs";

    # ericsson-tools.url = "git+file:/home/erikf/work/ericsson-tools/";
    # ericsson-tools.url = "git+ssh://git@github.com/ErikFrankling/ericsson-tools.git";
    # ericsson-tools.url = "git+https://github.com/ErikFrankling/ericsson-tools.git";
    # ericsson-tools.inputs.nixpkgs.follows = "nixpkgs";

    # Not updated daily: it installs the boot loader, so a bad version can leave
    # a machine that does not boot. Look again when a nixpkgs update breaks it.
    lanzaboote = {
      url = "github:nix-community/lanzaboote/v1.1.0";
      # url = "github:nix-community/lanzaboote/v0.4.3"; # broke: sets boot.bootspec.enable, removed in recent nixpkgs
      # url = "github:nix-community/lanzaboote";

      # Optional but recommended to limit the size of your system closure.
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Declarative partitioning; nixos-anywhere uses it to install a host
    # (hosts/samsung-ablo/disko.nix: LUKS2 root).
    disko.url = "github:nix-community/disko";
    disko.inputs.nixpkgs.follows = "nixpkgs";

    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
      # IMPORTANT: we're using "libgbm" and is only available in unstable so ensure
      # to have it up-to-date or simply don't specify the nixpkgs input
      inputs.nixpkgs.follows = "nixpkgs";
    };

    ags-shell.url = "github:ErikFrankling/AGS";
    # ags-shell.url = "/home/erikf/projects/personal/AGS";
    # Without this the shell builds against whatever nixpkgs the AGS flake has
    # pinned, which drifted far enough behind to ship a GTK 4 that predates the
    # prefers-color-scheme media query — so the popups stayed light while the
    # rest of the desktop was dark.
    ags-shell.inputs.nixpkgs.follows = "nixpkgs";

    determinate.url = "https://flakehub.com/f/DeterminateSystems/determinate/*";

    nixvirt.url = "https://flakehub.com/f/AshleyYakeley/NixVirt/*.tar.gz";
    nixvirt.inputs.nixpkgs.follows = "nixpkgs";

    llm-agents.url = "github:numtide/llm-agents.nix";

    helium.url = "github:AlvaroParker/helium-nix";
    helium.inputs.nixpkgs.follows = "nixpkgs";

    noctalia.url = "github:noctalia-dev/noctalia-shell";
    noctalia.inputs.nixpkgs.follows = "nixpkgs";

    # My own Quickshell desktop shell — the replacement for waybar + AGS.
    # `packages.default` is the installable build (QML copied into the store),
    # `homeManagerModules.default` is programs.erikshell. The working tree at
    # ~/projects/personal/quickshell stays the place to iterate: `nix run .`
    # there runs the same shell straight off disk, with hot reload.
    erikshell.url = "github:ErikFrankling/quickshell";
    erikshell.inputs.nixpkgs.follows = "nixpkgs";

    # claude-desktop.url = "github:k3d3/claude-desktop-linux-flake";
    # claude-desktop.inputs.nixpkgs.follows = "nixpkgs";
    # claude-desktop.inputs.flake-utils.follows = "flake-utils";

    # llamacpp-rocm.url = "github:hellas-ai/nix-strix-halo/feat/bootable-usb";
    # llamacpp-rocm.inputs.nixpkgs.follows = "nixpkgs";
    #
    # llama-cpp-flake.url = "github:ggml-org/llama.cpp";

    claude-desktop.url = "github:aaddrick/claude-desktop-debian";
    claude-desktop.inputs.nixpkgs.follows = "nixpkgs";

    opencode-desktop-nix.url = "github:tomsch/opencode-desktop-nix";
    opencode-desktop-nix.inputs.nixpkgs.follows = "nixpkgs";

    codex-desktop-linux.url = "github:ilysenko/codex-desktop-linux";
    # Do NOT follow nixpkgs: with the 2026-10-07 nixos-unstable the asar repack
    # step lists an empty archive layout and the build dies with "Official
    # app.asar layout is empty". Its own pinned nixpkgs builds fine.
    # codex-desktop-linux.inputs.nixpkgs.follows = "nixpkgs";
    codex-desktop-linux.inputs.flake-utils.follows = "flake-utils";

    # Granola (AI meeting notes). Proprietary, macOS/Windows only; this flake
    # repackages the official macOS .dmg onto the Linux Electron runtime.
    # Not in nixpkgs. Used on samsung-ablo (hosts/samsung-ablo/home.nix).
    granola.url = "github:howird/granola-flake";
    granola.inputs.nixpkgs.follows = "nixpkgs";
    granola.inputs.flake-utils.follows = "flake-utils";

    # Grok Bot, xAI's desktop agent app (proprietary, ships only as a .deb).
    # Not in nixpkgs yet (draft PR #558990). This flake extracts app.asar from
    # the official .deb and runs it on nixpkgs Electron, so it keeps the
    # Chromium sandbox on; the other flake (jordangarrison/grok-bot-flake)
    # keeps upstream's bundled Electron and needs --no-sandbox to work around
    # an upstream webview crash. Its package.nix asks for electron_42 (EOL,
    # insecure since nixpkgs 1d06008); modules/home-manager/desktop.nix
    # overrides that with the default electron. The native modules are all
    # N-API, so they load on any Electron version.
    grok-bot.url = "github:d-513/grok-bot-nix";
    grok-bot.inputs.nixpkgs.follows = "nixpkgs";

    # llamacpp-rocm.url = "github:hellas-ai/nix-strix-halo/feat/bootable-usb";
    # llamacpp-rocm.inputs.nixpkgs.follows = "nixpkgs";

    # Rex by its maker (Superlogical): the released binary. The lock records the
    # release's own address, so it keeps working after newer ones.
    rex.url = "https://pkgs.superlogical.com/rex/nix/stable.tar.gz";
    rex.inputs.nixpkgs.follows = "nixpkgs";

    batmon.url = "github:ErikFrankling/nvim";

    # Private NixOS additions (llama-swap models etc.). Local path while
    # developing — rebuild picks up changes without committing. Only used on
    # this machine.
    # Disabled 2026-10-14: the two RP models it added to llama-swap are no
    # longer used, and a path input only this machine has cannot be evaluated
    # anywhere else.
    # private.url = "path:/home/erikf/projects/personal/private-nix";

    voxtype.url = "github:peteonrails/voxtype";
    # Do NOT follow nixpkgs: voxtype's vulkan build needs its own pinned nixpkgs
    # (shaderc 2026.1 + vendored whisper.cpp w/ llama.cpp#15352). Forcing our
    # Oct-2025 nixpkgs (shaderc 2025.3) breaks the vulkan shader link.
    # voxtype.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    {
      self,
      nixpkgs,
      # utils,
      ...
    }@inputs:
    let
      system = "x86_64-linux";
      # llama-cpp-vulkan = inputs.llama-cpp-flake.packages.${system}.vulkan;
      pkgsOverlay = final: prev: {
        # Use nixpkgs_master for pkgs.llama-cpp-vulkan to avoid the custom one
        # llama-cpp-vulkan = prev.llama-cpp-vulkan;
      };
      pkgs = import nixpkgs {
        inherit system;
        config.allowUnfree = true;
        overlays = [ pkgsOverlay ];
      };
      pkgsMaster = import inputs.nixpkgs_master {
        inherit system;
        config.allowUnfree = true;
      };
      pkgsStable = import inputs.nixpkgs_stable {
        inherit system;
        config.allowUnfree = true;
      };
      pkgsUnstable = import inputs.nixpkgs_unstable {
        inherit system;
        config.allowUnfree = true;
      };
      otherPkgs = {
        inherit
          pkgsMaster
          pkgsStable
          pkgsUnstable
          # llama-cpp-vulkan
          ;
      };
      nixFormatter = pkgs.writeShellApplication {
        name = "dotfiles-nix-fmt";
        runtimeInputs = with pkgs; [
          findutils
          git
          nixfmt
        ];
        text = ''
          if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
            git ls-files -z -- '*.nix' | xargs -0 --no-run-if-empty nixfmt
          else
            find . -type f -name '*.nix' -print0 | xargs -0 --no-run-if-empty nixfmt
          fi
        '';
      };
    in
    {
      formatter.${system} = nixFormatter;

      # USB installer for the samsung-ablo laptop (hosts/samsung-ablo/README.md):
      # nix build --no-link --print-out-paths .#samsung-ablo-installer-img
      packages.${system} = {
        samsung-ablo-installer-img =
          (nixpkgs.lib.nixosSystem {
            modules = [
              ./hosts/samsung-ablo/installer.nix
              { nixpkgs.hostPlatform = system; }
            ];
          }).config.system.build.images.raw-efi;

        # One per packages/*.toml: the nightly job builds each by itself before
        # it takes a new version.
        boat = pkgs.callPackage ./packages/boat.nix { };
        capy = pkgs.callPackage ./packages/capy.nix { };
        factory-desktop = pkgs.callPackage ./packages/factory-desktop.nix {
          inherit (inputs.llm-agents.packages.${system}) wrapBuddy;
        };
        reason-desktop = pkgs.callPackage ./packages/reason-desktop.nix { };
        rex-tui = pkgs.callPackage ./packages/rex-tui.nix { };
        vakna = pkgs.callPackage ./packages/vakna.nix { };
        vercel = pkgs.callPackage ./packages/vercel.nix { };
      };

      nixosConfigurations = nixpkgs.lib.genAttrs [ "vm" "pc" "framework" "wsl" "samsung-ablo" ] (
        hostName:
        let
          username = "erikf";
        in
        nixpkgs.lib.nixosSystem {
          specialArgs = {
            inherit
              inputs
              hostName
              username
              otherPkgs
              # llama-cpp-vulkan
              # system
              ;
          };
          modules = [
            ./hosts/${hostName}/configuration.nix
            inputs.determinate.nixosModules.default
          ];
        }
      );

      homeConfigurations = nixpkgs.lib.genAttrs [ "erikf" "efeirar" ] (
        username:

        let
          homeDirectory = "/home/${username}";
          configHome = "${homeDirectory}/.config";

          # pkgs = import nixpkgs {
          #   inherit system;
          #   config.allowUnfree = true;
          #   # config.xdg.configHome = configHome;
          #   # overlays = [ ];
          # };

        in
        inputs.home-manager.lib.homeManagerConfiguration {
          inherit
            pkgs
            # system
            # username
            # homeDirectory
            ;
          extraSpecialArgs = {
            inherit inputs username otherPkgs;
            hostName = "hm";
          };

          # stateVersion = "25.05";
          # configuration = import ./host/hm/home.nix;
          modules = [ ./hosts/hm/home.nix ];
        }
      );

    };

}
