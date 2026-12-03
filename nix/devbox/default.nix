# Ubuntu owns the kernel, SSH and firewall. Nix pins service tools and source.
{ pkgs, production ? false }:
let
  # Keep the current production and legacy Doop releases pinned separately.
  revision = if production then "07a5f6a324e918a935a99e1d210801ae89f4d2b9" else "984883c56b6b3e4a86a138291cce174067ddbf85";
  publicHost = "doop.michaelosajeh.com";
  runtime = pkgs.symlinkJoin {
    name = "devbox-service-runtime";
    paths = with pkgs; [
      tailscale
      bun
      nodejs
      chromium
      dejavu_fonts
      liberation_ttf
      noto-fonts-color-emoji
    ];
  };
  source = pkgs.fetchzip {
    url = "https://github.com/kgoedecke/doop/archive/${revision}.tar.gz";
    hash = if production then "sha256-lrukGTWol6/Bggokc7nyJQR5TEHAcyj0j6USlaRCCN8=" else "sha256-lT8kGExVJGXO5ku224s69l/8yN7GQMILQ4EoBfdBhcA=";
  };
in
pkgs.runCommand (if production then "devbox-production-services" else "devbox-services") { } ''
  mkdir -p "$out/bin"
  cp -r ${./config} "$out/config"
  chmod u+w "$out/config"
  substitute ${./config/doop-cloudflared.service.in} "$out/config/doop-cloudflared.service" \
    --subst-var-by cloudflared ${pkgs.cloudflared}
  substitute ${./setup-cloudflare.sh} "$out/bin/setup-doop-cloudflare" \
    --subst-var-by publicHost ${publicHost} \
    --subst-var-by self "$out"
  substitute ${./setup.sh} "$out/bin/setup-devbox-services" \
    --subst-var-by runtime ${runtime} \
    --subst-var-by revision ${revision} \
    --subst-var-by source ${source} \
    --subst-var-by self "$out"
  ${pkgs.lib.optionalString production ''
    substitute ${./config/cliproxyapi.service.in} "$out/config/cliproxyapi.service" \
      --subst-var-by cliproxyapi ${pkgs.cliproxyapi}
    substitute ${./config/cliproxy-gateway.service.in} "$out/config/cliproxy-gateway.service" \
      --subst-var-by nginx ${pkgs.nginx}
    substitute ${./config/cliproxy-quota.service.in} "$out/config/cliproxy-quota.service" \
      --subst-var-by runtime ${runtime}
    substitute ${./setup-devbox-stage.sh} "$out/bin/setup-devbox-stage" \
      --subst-var-by self "$out"
  ''}
  substitute ${./connect-doop.sh} "$out/bin/connect-doop-tailnet" \
    --subst-var-by runtime ${runtime}
  substitute ${./connect-opencode.sh} "$out/bin/connect-opencode-tailnet" \
    --subst-var-by runtime ${runtime}
  substitute ${./connect-cliproxy.sh} "$out/bin/connect-cliproxy-tailnet" \
    --subst-var-by runtime ${runtime}
  chmod +x "$out/bin/"*
''
