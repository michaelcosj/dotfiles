# Client-side aliases. OpenSSH selects the normal local identity files.
# The devbox is reached over Tailscale (MagicDNS), so its public address stays
# out of this public repo.
{ ... }:
{
  programs.ssh = {
    settings = {
      devbox = {
        HostName = "devbox.danio-wezen.ts.net";
        User = "michael-devbox";
      };
      devbox-work = {
        HostName = "devbox.danio-wezen.ts.net";
        User = "synth-devbox";
      };
      devbox-legacy = {
        HostName = "devbox-legacy.danio-wezen.ts.net";
        User = "m";
      };
      devbox-legacy-work = {
        HostName = "devbox-legacy.danio-wezen.ts.net";
        User = "work";
      };
    };
  };
}
