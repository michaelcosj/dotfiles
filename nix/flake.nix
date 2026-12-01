{
  description = "Michael's nix-darwin and home-manager flake";

  inputs = {
    # x86_64-darwin support ends with nixpkgs 26.05 (EOL 2026-12-31); unstable
    # has already dropped it.
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-26.05-darwin";
    # Linux tracks unstable for fresher tools; Fedora still owns the OS itself.
    nixpkgs-linux.url = "github:NixOS/nixpkgs/nixos-unstable";
    nix-darwin.url = "github:LnL7/nix-darwin/nix-darwin-26.05";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";
    home-manager.url = "github:nix-community/home-manager/release-26.05";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    # home-manager master matches nixpkgs unstable (release branches only support their release).
    home-manager-linux.url = "github:nix-community/home-manager";
    home-manager-linux.inputs.nixpkgs.follows = "nixpkgs-linux";

    # Prebuilt Rex snapshot, pinned by flake.lock. Update with: nix flake update rex
    rex.url = "https://pkgs.superlogical.com/rex/nix/snapshot.tar.gz";
    rex.inputs.nixpkgs.follows = "nixpkgs-linux";

    # Herdr, built from source. Bump the tag to update. [https://herdr.dev/docs/install/#install-with-nix]
    herdr.url = "github:herdrdev/herdr/v0.9.3";
    # Not nixpkgs-linux: the Mac installs it too, and unstable has no x86_64-darwin.
    herdr.inputs.nixpkgs.follows = "nixpkgs";

    # Contabo Git pager; no dependency on Hunk in the Mac profile.
    hunk.url = "github:modem-dev/hunk";
    hunk.inputs.nixpkgs.follows = "nixpkgs-linux";

    # Rex Linux (rex-rune), a native Linux Rex client; Fedora desktop only.
    # Keep its own nixpkgs: the build needs a newer Rust and Zig. Update with:
    # nix flake update rex-rune
    # Pinned to a release tag: patches/rex-rune-local.patch is rebased per release.
    rex-rune.url = "github:shuv1337/rex-rune/v0.13.0";

    # Hex local voice dictation, Linux x86_64 only. Update with: nix flake update hex
    hex.url = "github:anomalyco/hex";
    hex.inputs.nixpkgs.follows = "nixpkgs-linux";
    hex.inputs.home-manager.follows = "home-manager-linux";

    # Declarative Flatpaks on Linux [https://github.com/gmodena/nix-flatpak]
    nix-flatpak.url = "github:gmodena/nix-flatpak/?ref=v0.8.0";

    # Homebrew [https://github.com/zhaofengli/nix-homebrew]
    nix-homebrew.url = "github:zhaofengli-wip/nix-homebrew";
  };

  outputs =
    {
      nixpkgs-linux,
      nix-darwin,
      nix-homebrew,
      nix-flatpak,
      home-manager,
      home-manager-linux,
      herdr,
      hunk,
      hex,
      rex,
      rex-rune,
      ...
    }:
    let
      configuration =
        { ... }:
        {
          nixpkgs.config.allowUnfree = true;
          # virtualisation.docker.enable = true;
        };
      mkLinuxHome =
        {
          username,
          host,
          modules,
        }:
        home-manager-linux.lib.homeManagerConfiguration {
          pkgs = import nixpkgs-linux {
            system = "x86_64-linux";
            config.allowUnfree = true;
          };
          extraSpecialArgs = {
            inherit
              herdr
              hunk
              hex
              rex
              rex-rune
              nix-flatpak
              ;
            homeConfiguration = "${username}@${host}";
          };
          modules = [
            ./home/common.nix
            ./home/linux/common.nix
            {
              home.username = username;
              home.homeDirectory = "/home/${username}";
              home.stateVersion = "26.05";
            }
          ]
          ++ modules;
        };
    in
    {
      # Build darwin flake using:
      # $ darwin-rebuild build --flake .#macbook
      darwinConfigurations.macbook = nix-darwin.lib.darwinSystem {
        modules = [
          configuration
          nix-homebrew.darwinModules.nix-homebrew
          {
            nix-homebrew = {
              enable = true;
              user = "synth";
              autoMigrate = true;
              # darwin.nix sets the brew environment; `brew shellenv` in every
              # shell is slow.
              enableBashIntegration = false;
              enableFishIntegration = false;
              enableZshIntegration = false;
            };
          }
          home-manager.darwinModules.home-manager
          { home-manager.extraSpecialArgs = { inherit herdr; }; }
          ./darwin.nix
        ];
      };

      # Ubuntu system services: pinned tools/source plus an explicit root installer.
      packages.x86_64-linux.devbox-services = import ./devbox {
        pkgs = import nixpkgs-linux {
          system = "x86_64-linux";
          config.allowUnfree = true;
        };
      };

      packages.x86_64-linux.contabo-services = import ./devbox {
        pkgs = import nixpkgs-linux {
          system = "x86_64-linux";
          config.allowUnfree = true;
        };
        contabo = true;
      };

      packages.x86_64-linux.tailscale-client = import ./tailscale-client {
        pkgs = import nixpkgs-linux { system = "x86_64-linux"; };
      };

      # Standalone Home Manager; the host distribution still owns the OS.
      homeConfigurations = {
        "m@fedora" = mkLinuxHome {
          username = "m";
          host = "fedora";
          modules = [
            ./home/linux/fedora.nix
            ./home/personal.nix
          ];
        };
        "m@devbox" = mkLinuxHome {
          username = "m";
          host = "devbox";
          modules = [
            ./home/linux/devbox.nix
            ./home/personal.nix
          ];
        };
        "michael-devbox@contabo" = mkLinuxHome {
          username = "michael-devbox";
          host = "contabo";
          modules = [
            ./home/linux/contabo.nix
            ./home/personal.nix
          ];
        };
        "synth-devbox@contabo" = mkLinuxHome {
          username = "synth-devbox";
          host = "contabo";
          modules = [
            ./home/linux/contabo.nix
            {
              programs.git.settings.user = {
                name = "michael";
                email = "michael@synthally.com";
                useConfigOnly = true;
              };
            }
          ];
        };
        "work@devbox" = mkLinuxHome {
          username = "work";
          host = "devbox";
          modules = [
            ./home/linux/devbox.nix
            {
              programs.git.settings.user = {
                name = "michael";
                email = "michael@synthally.com";
                useConfigOnly = true;
              };
            }
          ];
        };
      };
    };
}
