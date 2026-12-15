# Game-dev tools for the photoreal factory builder (Erik, 2026-12-15): agents
# build assets in code (Blender Python, procedural), one track uses Unreal
# Engine 5. pc only: the RX 7900 XT does the rendering; the laptops, wsl and
# vm do not import this.
{ pkgs, ... }:

let
  # Unreal Engine 5 is not in nixpkgs (nixpkgs#124963) and Epic gates the
  # download behind an Epic account (Linux binary zip from unrealengine.com, or
  # the source on GitHub after linking the accounts), so only the environment
  # it runs and builds in is declared here; the engine itself lives unpacked
  # in /mnt/data/unreal (see the attention item epic-unreal-access).
  #
  # The engine ships prebuilt glibc binaries, its own clang toolchain and .NET
  # (UnrealBuildTool) and #!/bin/bash scripts, so it needs an FHS root, which
  # nix-ld alone does not give. There is no maintained package or module to
  # reuse: Adrastie/NixOSUnreal is gone (404 in 2026-12) and its fork stopped
  # in 2025. The library list is the one VibeUE's flake (kevinpbuckley/VibeUE
  # PR #691, merged 2026-11-22) tested against the UE 5.9 Linux build, plus
  # what Setup.sh / GenerateProjectFiles.sh / make need for a source build.
  #
  #   unreal-fhs                                  # a shell inside it
  #   unreal-fhs -c 'vulkaninfo --summary'        # one command
  #   unreal-fhs -c /mnt/data/unreal/UE_5.x/Engine/Binaries/Linux/UnrealEditor
  unreal-fhs = pkgs.buildFHSEnv {
    name = "unreal-fhs";
    runScript = "bash";
    targetPkgs =
      p: with p; [
        # UnrealBuildTool's bundled .NET
        icu
        krb5
        openssl
        zlib
        # editor: GPU and display (Vulkan and Wayland are dlopen'ed)
        vulkan-loader
        libglvnd
        libGLU
        libdrm
        libgbm
        wayland
        libxkbcommon
        libx11
        libxcb
        libxext
        libxfixes
        libxrandr
        libxcomposite
        libxdamage
        libxcursor
        libxi
        libxinerama
        libxrender
        libxscrnsaver
        # editor: fonts, audio, desktop, CEF
        fontconfig
        freetype
        alsa-lib
        libpulseaudio
        dbus
        glib
        expat
        at-spi2-core
        cairo
        pango
        gtk3
        nss
        nspr
        cups
        zstd
        lz4
        xz
        bzip2
        util-linux
        systemd
        sqlite
        procps
        # source build: Setup.sh (GitDependencies), GenerateProjectFiles.sh,
        # make; xdg-utils for the .uproject mime registration Setup.sh does
        git
        gnumake
        python3
        which
        unzip
        xdg-utils
        xdg-user-dirs
        # `vulkaninfo` against the env's own loader: the first thing to check
        # when the editor does not find the GPU
        vulkan-tools
      ];
  };
in
{
  environment.systemPackages = [
    # Blender built with ROCm, so Cycles renders on the 7900 XT through HIP
    # (blender-hip was removed for this; cache.nixos.org builds it).
    pkgs.pkgsRocm.blender
    unreal-fhs
    # Frame captures of the UE editor / Vulkan renderer and of Blender's
    # viewport, to see why a scene is slow or renders wrong.
    pkgs.renderdoc
    # vulkaninfo / vkcube on the host: is the GPU and its driver visible.
    pkgs.vulkan-tools
    # Node-based procedural PBR materials (albedo/normal/roughness/height
    # maps) for the machines; same procedural approach as the Blender scripts.
    pkgs.material-maker
    # Edit, trim and check generated SFX (machine hum, clanks, conveyors).
    pkgs.audacity
  ];
}
