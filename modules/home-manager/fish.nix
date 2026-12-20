{
  pkgs,
  config,
  hostName,
  username,
  ...
}:

let
  rebuildScript = pkgs.writeScriptBin "rebuild" ''
    #!${pkgs.fish}/bin/fish
    # Builds the dotfiles checkout it is run from (a clone or worktree of this
    # repo), else ~/.dotfiles.
    set -l dir /home/${username}/.dotfiles
    set -l top (git rev-parse --show-toplevel 2>/dev/null)
    if test -n "$top"; and test -f "$top/flake.nix"; and test -d "$top/modules/nixos/agent-priority"
      set dir $top
    end
    cd $dir
    echo "rebuild: deploying $dir"
    set -l cg (cat /proc/self/cgroup)
    set -l agent 0
    if string match -q '*/app-t3code.slice/*' -- $cg; and not string match -q '*/t3code-terminal-*' -- $cg
      set agent 1
    end

    # A flake only sees files git knows. Erik's rebuild stages everything; an
    # agent's does not, because ~/.dotfiles holds other sessions' scratch files
    # and half-done work (agents commit their own files first).
    if test $agent = 0
      git add -A
    else
      set -l untracked (git ls-files --others --exclude-standard -- flake.nix hosts modules)
      if test -n "$untracked"
        echo "rebuild: not in the build until committed or git-added: $untracked" >&2
      end
    end

    if [ -z "$argv" ]
      set argv "switch"
    end

    # nixos-remote-switch (modules/nixos/agent-priority): the deploy guards,
    # evaluation here (uncached builds go to the homelab builder), activation.
    # `rebuild --remote` evaluates and builds on the homelab instead.
    # `rebuild --local` is the old nh path without the guards, Erik's fallback.
    if contains -- --local $argv; and test $agent = 1
      echo "rebuild --local skips the deploy guards; agents use plain rebuild (or --remote)." >&2
      exit 1
    end
    set -l action (string match -v -- '--*' $argv)[1]
    test -n "$action"; or set action switch
    if command -q nixos-remote-switch; and not contains -- --local $argv
      if contains -- --remote $argv
        set -lx NIXOS_SWITCH_REMOTE 1
        nixos-remote-switch $action $dir; or exit 1
      else
        nixos-remote-switch $action $dir; or exit 1
      end
    else
      set argv (string match -v -- --local $argv)
      test -n "$argv"; or set argv switch
      # sudo nixos-rebuild $argv --fast --flake /home/${username}/.dotfiles#${hostName}
      # `or exit 1`: until 2026-12-20 a failed nh fell through to the
      # Hyprland reload below, whose "ok" read as a successful rebuild.
      nh os $argv /home/${username}/.dotfiles --hostname ${hostName}; or exit 1
    end
    # The commit now running. auto-update (modules/nixos/auto-update.nix)
    # never switches to a homelab build older than it.
    if contains -- $action switch test
      set -l rev (git -C $dir rev-parse HEAD 2>/dev/null)
      if test -n "$rev"
        mkdir -p ~/.local/state/auto-update
        echo $rev > ~/.local/state/auto-update/deployed-rev
      end
    end
    hyprctl reload >/dev/null 2>&1
    echo "rebuild: $action succeeded"
  '';

  # Runs the script against stubs at build time, so a rebuild that reports
  # success after a failed nh or nixos-remote-switch cannot ship again.
  rebuildTested = pkgs.runCommand "rebuild" { nativeBuildInputs = [ pkgs.fish ]; } ''
    export HOME=$TMPDIR
    mkdir stubs
    printf '#!/bin/sh\ncase "$*" in *"rev-parse HEAD") echo deadbeef ;; esac\n' > stubs/git
    printf '#!/bin/sh\necho ok\n' > stubs/hyprctl
    printf '#!/bin/sh\nexit "$STUB_EXIT"\n' > stubs/nh
    chmod +x stubs/*
    export PATH=$PWD/stubs:$PATH
    run() { STUB_EXIT=$1 fish ${rebuildScript}/bin/rebuild switch > out 2>&1; }
    fail() { echo "FAIL: $1"; cat out; exit 1; }
    if run 1; then fail "exit 0 after nh failed"; fi
    if grep -qE 'ok|succeeded' out; then fail "reported success after nh failed"; fi
    rev=$HOME/.local/state/auto-update/deployed-rev
    if [ -e $rev ]; then fail "recorded a deployed commit after nh failed"; fi
    run 0 || fail "failed although nh succeeded"
    grep -q 'rebuild: switch succeeded' out || fail "no success line"
    grep -qx deadbeef $rev || fail "deployed commit not recorded"
    printf '#!/bin/sh\nexit 1\n' > stubs/nixos-remote-switch
    chmod +x stubs/nixos-remote-switch
    if run 0; then fail "exit 0 after nixos-remote-switch failed"; fi
    mkdir $out
    ln -s ${rebuildScript}/bin $out/bin
  '';
in
{
  # home.file = {
  #   ".config/fish/conf.d/config.fish" = {
  #     source = ./config.fish;
  #   };
  #
  #   # ".config/fish/conf.d" = {
  #   #   source = ./conf.d;
  #   #   recursive = true;
  #   # };
  # };

  # xdg.configFile."fish/fish_variables".source = config.lib.file.mkOutOfStoreSymlink ./fish_variables;

  home.packages = [
    rebuildTested
    pkgs.fastfetch
    pkgs.onefetch
  ];

  programs.fish = {
    enable = true;

    functions = {
      push = ''
        git pull
        git add -A
        git commit -am "$argv"
        git push
      '';

      eww_reload = ''
        pkill eww
        eww daemon --config /home/${username}/.dotfiles/modules/home-manager/eww/ 
        eww open bar --config /home/${username}/.dotfiles/modules/home-manager/eww/ 
      '';

      nvim-update = ''
        cd /home/${username}/projects/personal/nvim/
        git pull
        git add -A

        if [ -z "$argv" ]
          set argv "Update"
        end

        git commit -am "$argv"
        git push

        cd /home/${username}/.dotfiles
        git pull
        nix flake update nvim
        rebuild
        git add flake.lock
        git commit -am "Update nvim"
        git push
      '';

      fish_greeting = ''
        fastfetch
      '';

      cd = {
        wraps = "cd";
        body = ''
          builtin cd $argv || return
          check_directory_for_new_repository
        '';
      };

      check_directory_for_new_repository = ''
        set current_repository (git rev-parse --show-toplevel 2> /dev/null)
        if [ "$current_repository" ] && \
          [ "$current_repository" != "$last_repository" ]
          onefetch
        end
        set -gx last_repository $current_repository
      '';
    };

    shellAliases = {
      ls = "ls -oAhp --color=auto";
      grep = "grep --color=auto";
      xclients = "xlsclients";
      n = "nvim";
      g = "git";
    };

    interactiveShellInit = ''
      set -g theme_display_date no

      if isatty stdin
        stty -ixon
      end

      # Replay the palette the shell last published, so a terminal opened now
      # matches the ones that already recoloured from the live OSC broadcast.
      if isatty stdout; and test -r $HOME/.cache/wal/sequences
        cat $HOME/.cache/wal/sequences
      end
    '';

    shellInit = ''

      if test "$TERM_PROGRAM" = "kiro"
          exec /bin/env bash --login
      end
      fish_add_path --path $HOME/.dotfiles/bin $HOME/Downloads/zig 
      set -gx GTK_THEME Adwaita:dark
      set -gx GTK2_RC_FILES /usr/share/themes/Adwaita-dark/gtk-2.0/gtkrc
      set -gx QT_STYLE_OVERRIDE adwaita-dark
      set -gx HISTCONTROL ignoredups
      set -gx MOZ_USE_XINPUT2 1
      set -gx NIXPKGS_ALLOW_UNFREE 1
      set -gx EDITOR nvim
      set -gx NIXPKGS_ALLOW_INSECURE 1
      set -gx LIBVIRT_DEFAULT_URI qemu:///system
    '';

    loginShellInit = ''
      if not set -q SSH_TTY
        if test -z "$DISPLAY" -a "$XDG_VTNR" = 1
          start-hyprland
        end
      end
    '';

    plugins = [
      # Enable a plugin (here grc for colorized command output) from nixpkgs
      {
        name = "bobthefish";
        src = pkgs.fishPlugins.bobthefish.src;
      }
      # Manually packaging and enable a plugin
      {
        name = "z";
        src = pkgs.fetchFromGitHub {
          owner = "jethrokuan";
          repo = "z";
          rev = "e0e1b9dfdba362f8ab1ae8c1afc7ccf62b89f7eb";
          sha256 = "0dbnir6jbwjpjalz14snzd3cgdysgcs3raznsijd6savad3qhijc";
        };
      }
    ];
  };
}
