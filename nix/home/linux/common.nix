# Shared Linux user environment, for desktops and headless devboxes.
{
  config,
  pkgs,
  lib,
  rex,
  homeConfiguration,
  ...
}:
{
  imports = [ rex.homeManagerModules.default ];

  targets.genericLinux.enable = true;
  # genericLinux enables GPU integration by default; headless machines must not.
  targets.genericLinux.gpu.enable = lib.mkDefault false;

  home.packages = with pkgs; [
    # rex-view is a Bun script. macOS has Bun in ~/.bun (fish.nix).
    bun
    # Fonts for headless hosts, which have none (rex-view draws chart and
    # diagram text with them). Desktops add their own on top (desktop.nix).
    dejavu_fonts
    noto-fonts
    noto-fonts-color-emoji
    jetbrains-mono
    antigravity-cli
    # nixpkgs lags behind Claude Code releases (and the models they add).
    (callPackage ../../pkgs/claude-code-bin.nix { })
    # Use the official prebuilt release instead of compiling the Rust workspace.
    (callPackage ../../pkgs/codex-bin.nix { })
    # Elyx design-file CLI for agents; its skills are in config/agents/skills.
    (callPackage ../../pkgs/elyx.nix { })
    gcc
    # Pi installs extension packages with npm, even outside a project Node environment.
    nodejs
    (callPackage ../../pkgs/pi-coding-agent.nix { })
    svelte-language-server
    unar
  ];

  # Nix owns the installed Claude Code version.
  home.sessionVariables.DISABLE_AUTOUPDATER = "1";

  # Lets Nix programs find the fonts above; desktop.nix sets it too.
  fonts.fontconfig.enable = true;
  # A complete fontconfig file. Home Manager's conf.d is read only through
  # /etc/fonts/fonts.conf, and a headless host may have no /etc/fonts.
  xdg.configFile."fontconfig/fonts.conf".text = ''
    <?xml version="1.0"?>
    <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
    <fontconfig>
      <include ignore_missing="yes">${pkgs.fontconfig.out}/etc/fonts/fonts.conf</include>
      <include ignore_missing="yes">${config.xdg.configHome}/fontconfig/conf.d</include>
      <dir>${config.home.profileDirectory}/share/fonts</dir>
    </fontconfig>
  '';

  programs.rex.enable = true;
  services.rex.enable = true;

  nix = {
    package = pkgs.nix;
    gc.automatic = true;
    settings = {
      experimental-features = "nix-command flakes";
      # Nix builds one derivation at a time unless told otherwise, and the
      # host nix.conf doesn't set this. Source builds such as Hex (one
      # derivation per Rust crate) then run serially. nix-darwin already
      # defaults to auto.
      max-jobs = "auto";
    };
  };

  programs.fish.functions.nix-rebuild.body = ''
    home-manager switch --flake "$HOME/.dotfiles/nix#${homeConfiguration}" $argv; or return
  '';
}
