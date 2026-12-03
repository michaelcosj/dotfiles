# Ubuntu devbox services and hardening

This is an explicit root deployment for an Ubuntu VPS with multi-user Nix.
It does not convert Ubuntu to NixOS. Ubuntu still owns the kernel, SSH,
firewall, systemd, and base-system security updates. Home Manager still owns
personal development tools and Rex. Do not install a second Tailscale daemon
through apt or Home Manager.

For a fresh production devbox, use the
[production staging instructions](#stage-a-fresh-production-devbox).

## Legacy single-service deployment

1. Run `nix/scripts/setup-ubuntu-devbox` with your public key. Keep the provider's
   recovery console available. Copy a separate dotfiles checkout to each account.
2. Apply Home Manager as described in `nix/README.md`.
3. Test a **second** SSH session with keys only, including the recovery account:

   ```sh
   ssh -o PreferredAuthentications=publickey -o PasswordAuthentication=no devbox
   ```

   Test the recovery account the same way, by its address and name (kept outside
   this repo).

4. As `m` on the VPS, build the locked service configuration:

   ```sh
   nix build "$HOME/.dotfiles/nix#devbox-services" \
     --out-link "$HOME/.local/opt/devbox-services"
   sudo "$HOME/.local/opt/devbox-services/bin/setup-devbox-services" \
     --ssh-key-access-confirmed
   ```

   Use the Git-backed flake so untracked credentials and runtime files stay
   outside the Nix store. Deployment files must be tracked in Git. During
   development, `git add --intent-to-add nix/devbox` includes new source files
   without staging their contents. Do not use `path:` on this checkout: it can
   include ignored credentials.
5. Enroll the **host** in your intended tailnet (separate from Rex's devices):

   ```sh
   sudo tailscale up --hostname=devbox --accept-routes=false --accept-dns=false
   ```

   Open the login URL and approve the device. Enable MagicDNS and HTTPS
   certificates in the tailnet's DNS settings. Certificate hostnames enter
   public Certificate Transparency logs; the service remains private.
6. Enable private HTTPS and set Doop's canonical auth/MCP origin:

   ```sh
   sudo connect-doop-tailnet
   sudo tailscale serve status
   ```

   This uses **Serve**, not public **Funnel**. Review tailnet ACLs/grants: a
   tailnet's default policy can allow all members. Limit access to the intended
   people/devices; keep Doop's own account authentication enabled.

   Optionally publish each account's OpenCode server (a Home Manager user
   service, loopback ports 4096 for `work` and 4097 for `m`):

   ```sh
   sudo connect-opencode-tailnet   # work → :8443, m → :10000
   ```

   Clients log in as `opencode` with the password in that account's
   `~/.config/opencode/service.json`.
7. Install Ubuntu updates, then reboot in an agreed maintenance window:

   ```sh
   sudo apt-get update
   sudo apt-get upgrade
   sudo reboot
   ```

   Check key-based SSH and the Tailscale HTTPS URL again after reboot.

For Tailscale-only access, no Caddy, custom domain, public 80/443, subnet routes,
or exit-node configuration is needed. An optional [Cloudflare Tunnel](CLOUDFLARE.md)
provides public OAuth/MCP access for cloud agents outside the tailnet. Public TCP 22 remains open for key-only recovery. UDP 41641 permits
Tailscale direct connections. Do not remove SSH recovery until tailnet access
has been tested. Rex's embedded nodes keep their own identities; with inbound
filtering they might need relay connections. Check connectivity if latency changes.

## Stage a fresh production devbox

Apply Home Manager profile `michael@devbox` as the `michael-devbox` login
and `synth@devbox` as the `synth-devbox` login. Profile names do not depend on
the VPS provider or hostname. Verify both key-only SSH logins and personal
sudo. Then build and run the staging installer on the fresh host:

```sh
nix build "$HOME/.dotfiles/nix#devbox-production-services" \
  --out-link "$HOME/.local/opt/devbox-production-services"
sudo "$HOME/.local/opt/devbox-production-services/bin/setup-devbox-stage" \
  --ssh-key-access-confirmed
```

It installs the existing Doop deployment with tighter cgroup limits and a
separate native CLIProxyAPI unit with a generated test key, no provider state,
and management disabled. Work clients can use the local API-only gateway at
`http://127.0.0.1:8319/v1` with an API key. Do not publish the raw backend port
`8317`; the gateway accepts only normalized `/v1` paths. Host-level Tailscale
starts but does not enroll. There is no Serve or Cloudflare publication. The
UID-based firewall rules are for local connections; tailnet policy is a
separate requirement before exposing either service. Keep SSH recovery unchanged until
verified console recovery. Do not use this installer to replace existing
Doop or proxy state.

### Optional T3 Code quota source

On an existing production deployment, restrict the proxy's tailnet ingress to the
same normalized `/v1` paths as the work gateway, with a 404 fallback. Do this
before enabling the local quota route: the tailnet ingress must not forward it.

- Put the existing CLIProxyAPI management key in `/etc/devbox/cliproxy-quota.key`
  (root-owned, mode `0600`). Use the original key, not the bcrypt hash.
- Install `cliproxy-quota.ts` in `/etc/devbox/` and the generated
  `cliproxy-quota.service` in `/etc/systemd/system/`. Reload systemd and enable
  the service. It reads the key through systemd credentials and serves only
  sanitized quota JSON over a Unix socket.
- Install `cliproxy-quota-route.conf` in `/etc/devbox/cliproxy-gateway.d/` and
  the updated `cliproxy-gateway.conf` in `/etc/devbox/`. Validate and reload
  Nginx. Both `/t3-quota` and `/v0/management/*` must return 404 on the tailnet.
- In T3 Code, use **Add HTTP source** without a token:
  `http://127.0.0.1:8319/t3-quota` on the production devbox or
  `http://127.0.0.1:8317/t3-quota` through the legacy work bridge.
  This source reports limits only; it cannot redeem reset credits.

#### Native T3 limits and pacing (optional)

The same adapter can serve T3 Code's **Add hub** protocol from its quota
cache. Add `LoadCredential=hub-key:/etc/devbox/cliproxy-usage-hub.key` to a
`cliproxy-quota.service` drop-in. The file must be root-owned, mode `0600`,
and contain a separate random 32-byte key encoded as 64 hex digits. Never
use the actual proxy management key for this setting.

With that credential present, the adapter listens on loopback port `18320`.
Set the native hub URL in the production T3 environment to
`http://127.0.0.1:18320/t3-usage-hub` and use the separate quota key. After
checking the native cards and pacing lines, disable the old HTTP source in
that environment. Do not change the provider's inference endpoint. Do not
add this listener or any of its paths to Nginx or Tailscale Serve. A remote
legacy environment needs a separate, work-account-restricted connection;
its existing inference bridge is not changed by this setup.

The listener returns synthetic account IDs, cached quota fields, and the
expiry times of available Codex reset credits. T3 Code shows the count and
next expiry. Credit IDs are display-only. T3 Code can show a reset button,
but the listener rejects redemption. Redeem credits outside this adapter.
The listener never forwards requests or exposes auth file contents. The
normal HTTP source stays available for rollback.

## What is reproducible

- Nix package versions are pinned by `nix/flake.lock` (`nixpkgs-linux`).
- Doop source is pinned by commit and archive hash in `default.nix`.
- Dependencies use the upstream frozen `bun.lock`.
- SSH policy, firewall rules, system services, and backup policy are in this directory.
- Nix owns the runtime closure, including Tailscale, Node, Bun, Chromium and fonts.
  The installer registers a root-owned GC root so normal GC cannot remove it.

**Doop's dependency download and client build run at deployment time with Bun.**
They are not a sandboxed, hermetic Nix application derivation. The runtime and
source are Nix-managed, but dependency installation still requires the upstream
package registry. Ubuntu packages are updated for security, not pinned by Nix.

Do not put signing secrets, API keys, Tailscale state, or personal credentials
in Nix expressions or the Nix store.

## Isolation and storage

- `doop` is a non-login, non-sudo system account.
- The source/build is root-owned under `/var/lib/doop/releases`; `/var/lib/doop/app`
  selects the release. The Node server binds only `127.0.0.1:4400`.
- Writable database and assets: `/var/lib/doop/data` (PGlite and `assets/`).
- Cache: `/var/lib/doop/cache`.
- Private environment: `/etc/doop/environment`, root-only 0600, loaded by systemd.
- Systemd provides filesystem restrictions, private devices/tmp, no new privileges,
  no capabilities, and a 3 GiB memory limit. Chromium runs without its own sandbox,
  as required by this deployment; the system service restrictions are not a VM.
- Original personal-service data/config are retained after first migration for
  recovery, but that service is disabled. Do not restart the old user service.

Signup remains available to people permitted to access the service. To share
beyond a trusted personal tailnet, configure verified email/SSO and review signup
policy. Do not treat an unverified email-domain allowlist as an identity check.

## Backups and migration

`doop-backup.timer` runs daily near 04:30 UTC and keeps seven local archives.
It briefly stops Doop to copy PGlite consistently. Archives include the database,
uploaded assets, `/etc/doop` (including the signing secret and any model keys),
and `/etc/cloudflared-doop` when the optional public tunnel is configured.
They are root-only under `/var/backups/doop`. Run and inspect a backup with:

```sh
sudo systemctl start doop-backup.service
sudo systemctl status doop-backup.service
sudo tar -tzf /var/backups/doop/doop-<timestamp>.tar.gz
```

**Local backups do not protect against VPS loss.** Copy them to encrypted offsite
storage. Offsite credentials/destination are not configured by this deployment.
A restore test is still required before relying on backups.

On a replacement VPS, deploy the configuration, stop Doop, then restore
`var/lib/doop/data` and `etc/doop` from an archive as root. Set the data owner to
`doop:doop`, rerun the installer to refresh machine-specific font/runtime paths,
then start Doop. Enroll a new Tailscale host and run `connect-doop-tailnet` to set
its correct URL. Keep the signing secret to preserve encrypted/signed account data.
Tailscale device identity is separate at `/var/lib/tailscale`; normally enroll a
new node rather than run two hosts with the same restored identity.

## Operations and updates

```sh
sudo systemctl status doop tailscaled doop-backup.timer
sudo journalctl -u doop -n 100 --no-pager
sudo tailscale status
sudo tailscale serve status
sudo ufw status verbose
sudo sshd -T
curl -fsS http://127.0.0.1:4400/healthz
```

Update `nix/flake.lock` deliberately for runtime security updates. Update Doop's
commit/hash together in `default.nix`, then rebuild and
rerun the installer. Back up before updates. The installer validates its loopback
listener patch against upstream and fails if it no longer matches.

The installer does not revoke existing SSH keys, remove administrative access
from `m`, reset existing firewall rules, or audit third-party tunnels. Such changes
need a separate review. Password and root SSH login are disabled; forwarding is
kept for development tunnels. SSH config before the first hardening is retained
under `/var/backups/devbox-hardening`.
