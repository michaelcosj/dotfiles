# The Contabo logins run development tools and Rex, not the app services.
{ config, hunk, lib, pkgs, ... }:
{
  imports = [ hunk.homeManagerModules.default ];

  programs.delta.enable = lib.mkForce false;
  programs.hunk = {
    enable = true;
    enableGitIntegration = true;
  };

  services.rex.tailscale = {
    enable = true;
    hostname = config.home.username;
    allowTailnetMembers = false;
  };

  # Use per-user GitHub HTTPS credentials. Do not copy them from the old host.
  programs.git.settings.credential =
    lib.genAttrs [ "https://github.com" "https://gist.github.com" ]
      (_: {
        helper = [
          ""
          "!${lib.getExe pkgs.gh} auth git-credential"
        ];
      });

  programs.fish.interactiveShellInit = lib.mkAfter ''
    set -gu dotfiles_directory_icon_color ${if config.home.username == "synth-devbox" then "magenta" else "white"}
  '';
}
