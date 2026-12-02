# macOS-only home-manager config. GUI apps come from Homebrew casks in ../darwin.nix.
{ pkgs, ... }:
{
  imports = [
    ./desktop.nix
    ./personal.nix
  ];

  home.packages = with pkgs; [
    # Linux gets it from linux/common.nix.
    jetbrains-mono
    docker
    docker-compose
    pngpaste
  ];

  # Load the passphrase-protected key into the agent from the Keychain on first
  # use, so non-interactive git (agents, scripts) can push after a reboot.
  # UseKeychain is Apple's OpenSSH option; IgnoreUnknown keeps Nix's OpenSSH
  # from rejecting it.
  programs.ssh.settings."*" = {
    IgnoreUnknown = "UseKeychain";
    AddKeysToAgent = "yes";
    UseKeychain = "yes";
    IdentityFile = "~/.ssh/id_ed25519";
  };

  # nix-darwin activates as root.
  programs.fish.functions.nix-rebuild.body = ''
    sudo darwin-rebuild switch --flake "$HOME/.dotfiles/nix#macbook" $argv
  '';
}
