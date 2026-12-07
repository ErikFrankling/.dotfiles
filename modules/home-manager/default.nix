{
  config,
  pkgs,
  lib,
  username,
  inputs,
  otherPkgs,
  ...
}:

let
  # Vercel CLI: nixpkgs removed nodePackages.vercel (2026-03); repack the
  # official standalone Linux x64 binary and run it through the host's nix-ld.
  # Wrap with --set-default SSL_CERT_FILE because ca-distrust.nix sets
  # NODE_OPTIONS=--use-openssl-ca globally and the prebuilt binary's OpenSSL
  # looks for /etc/ssl/cert.pem (absent on NixOS) if SSL_CERT_FILE is unset.
  vercel = pkgs.stdenvNoCC.mkDerivation {
    pname = "vercel-cli";
    version = "68.6.0";
    src = pkgs.fetchurl {
      url = "https://registry.npmjs.org/@vercel/vc-native-linux-x64/-/vc-native-linux-x64-68.6.0.tgz";
      hash = "sha512-ogm93LedFIhHhMsi+3SPUYXsZtEqtSAsg48tzaFy4OEDedY1IW0j0WjTo+eKURKGbHz4RdRTTAzYC6mvQe20KA==";
    };
    nativeBuildInputs = [ pkgs.makeWrapper ];
    installPhase = ''
      mkdir -p $out/bin
      install -m755 bin/vercel $out/bin/vercel
      wrapProgram $out/bin/vercel --set-default SSL_CERT_FILE /etc/ssl/certs/ca-bundle.crt
      ln -s vercel $out/bin/vc
    '';
    dontFixup = true;
  };
in
{
  imports = [
    # ./nixvim
    ./fish.nix
    ./tmux.nix
    ./rust.nix
    ./scripts
    ./zellij
  ];

  nixpkgs.config.allowUnfree = true;

  # Fish enables this by default. It make rebuilds slow
  programs.man.generateCaches = false;

  # Home Manager needs a bit of information about you and the paths it should
  # manage.
  home.username = "${username}";
  home.homeDirectory = "/home/${username}";

  # This value determines the Home Manager release that your configuration is
  # compatible with. This helps avoid breakage when a new Home Manager release
  # introduces backwards incompatible changes.
  #
  # You should not change this value, even if you update Home Manager. If you do
  # want to update the value, then make sure to first check the Home Manager
  # release notes.
  home.stateVersion = "25.05"; # Please read the comment before changing.

  # The home.packages option allows you to install Nix packages into your
  # environment.
  home.packages = with pkgs; [
    # # Adds the 'hello' command to your environment. It prints a friendly
    # # "Hello, world!" when run.
    # pkgs.hello

    # # It is sometimes useful to fine-tune packages, for example, by applying
    # # overrides. You can do that directly here, just don't forget the
    # # parentheses. Maybe you want to install Nerd Fonts with a limited number of
    # # fonts?
    # (pkgs.nerdfonts.override { fonts = [ "FantasqueSansMono" ]; })

    # # You can also create simple shell scripts directly inside your
    # # configuration. For example, this adds a command 'my-hello' to your
    # # environment:
    # (pkgs.writeShellScriptBin "my-hello" ''
    #   echo "Hello, ${config.home.username}!"
    # '')
    age
    dos2unix
    wget
    inputs.nvim.packages.${pkgs.stdenv.hostPlatform.system}.nvim
    btop
    fzf
    ripgrep
    nix-prefetch-github
    nixfmt
    jq
    tree
    powershell
    sshfs
    mosh
    kubernetes-helm
    typst
    gh
    # Cloudflare's CLIs: `cf` (the new one, the whole Cloudflare API; `cf auth login` once per machine) and wrangler
    # (Workers projects that still use it).
    cf
    wrangler
    kubectl
    # Google Cloud's CLI (`gcloud`, `gsutil`, `bq`); its login lives in ~/.config/gcloud.
    google-cloud-sdk
    # Vercel's CLI (`vercel`, `vc`); its login lives in ~/.local/share/com.vercel.cli.
    vercel
  ];

  # Home Manager is pretty good at managing dotfiles. The primary way to manage
  # plain files is through 'home.file'.
  home.file = {
    # # Building this configuration will create a copy of 'dotfiles/screenrc' in
    # # the Nix store. Activating the configuration will then make '~/.screenrc' a
    # # symlink to the Nix store copy.
    # ".screenrc".source = dotfiles/screenrc;

    # ".config/nvim/" = {
    #   source = ../../nvim;
    #   recursive = true;
    # };

    # # You can also set the file content immediately.
    # ".gradle/gradle.properties".text = ''
    #   org.gradle.console=verbose
    #   org.gradle.daemon.idletimeout=3600000
    # '';
  };

  programs = {
    git = {
      enable = true;
      package = pkgs.gitFull;
      lfs.enable = true;
      settings = {
        user = {
          name = "Erik Frankling";
          email = "erik.frankling@frankling.se";
        };
        pull.rebase = false;
        credential.helper = "libsecret";
        init.defaultBranch = "main";
      };

      includes = [
        {
          condition = "gitdir:~/work/**";
          contents = {
            user.email = "erik.frankling@ericsson.com";
          };
        }
        {
          # Ablo work repos: Vercel and the team see the work identity, not frankling.se
          condition = "gitdir:~/projects/ablo/**";
          contents = {
            user.email = "erik@abloatai.com";
          };
        }
        {
          condition = "gitdir:~/kth/**";
          contents = {
            user.email = "erikfran@kth.se";
          };
        }
        {
          condition = "gitdir:~/.dotfiles/.git";
          contents = {
            core.hooksPath = "~/.dotfiles/.githooks";
          };
        }
      ];
    };

    direnv = {
      enable = true;
      # enableFishIntegration = true;
      nix-direnv.enable = true;
    };
  };

  nix.package = lib.mkForce pkgs.nix;
  nix.settings = {
    # No cores/max-jobs here: the client sends them to the daemon, which
    # applies them even for untrusted users, and that overrode the system's
    # limits (modules/nixos/agent-priority.nix) with 16 jobs x all cores.
    experimental-features = [
      "nix-command"
      "flakes"
    ];
  };

  home.sessionVariables = {
    # EDITOR = lib.mkForce "/home/${username}/.nix-profile/bin/nvim";
  };

  # Let Home Manager install and manage itself.
  programs.home-manager.enable = true;
}
