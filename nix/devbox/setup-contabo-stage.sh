#!/bin/bash
# Fresh local staging only. Do not enroll the host or publish a Serve route.
set -euo pipefail
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077
if [[ $EUID != 0 || ${1:-} != --ssh-key-access-confirmed ]]; then
  echo 'Usage: sudo setup-contabo-stage --ssh-key-access-confirmed' >&2
  exit 1
fi
self='@self@'
personal=$(id -u michael-devbox)
work=$(id -u synth-devbox)
if [[ $personal == "$work" || $personal == 0 || $work == 0 ]]; then
  echo 'Expected separate non-root login UIDs' >&2
  exit 1
fi
command -v nft >/dev/null
if [[ -e /var/lib/doop || -e /var/lib/cliproxyapi ]]; then
  echo 'Refusing to replace existing service state' >&2
  exit 1
fi

install -d -m 0755 /etc/devbox /etc/systemd/system/doop.service.d
rules=$(mktemp /etc/devbox/.local-access.XXXXXX)
trap 'rm -f -- "$rules"' EXIT
# Match all local destination addresses, including IPv6 and the host tailnet IP.
# A separate output hook also applies when UFW accepts loopback traffic.
cat > "$rules" <<EOF
destroy table inet devbox_local_access
table inet devbox_local_access {
  chain output {
    type filter hook output priority -10; policy accept;
    fib daddr type local meta skuid $work tcp dport { 4400, 443 } counter reject with tcp reset
    fib daddr type local meta skuid { $personal, $work } tcp dport 8317 counter reject with tcp reset
    fib daddr type local meta skuid $personal tcp dport { 8318, 8319 } counter reject with tcp reset
  }
}
EOF
nft --check -f "$rules"
mv -T "$rules" /etc/devbox/local-access.nft
install -m 0644 "$self"/config/devbox-local-access.service /etc/systemd/system/
install -m 0644 "$self"/config/contabo-doop.conf /etc/systemd/system/doop.service.d/50-contabo.conf
systemctl daemon-reload
systemctl reload-or-restart devbox-local-access.service

# Reuse the tested SSH, firewall, Doop, Tailscale daemon, and backup setup.
"$self"/bin/setup-devbox-services --ssh-key-access-confirmed

if ! id cliproxyapi >/dev/null 2>&1; then
  useradd --system --user-group --home-dir /var/lib/cliproxyapi --shell /usr/sbin/nologin cliproxyapi
fi
[[ $(id -Gn cliproxyapi) == cliproxyapi ]]
install -d -m 0700 -o cliproxyapi -g cliproxyapi /var/lib/cliproxyapi /var/lib/cliproxyapi/auth
key=$(python3 -c 'import secrets; print(secrets.token_hex(24))')
cat > /var/lib/cliproxyapi/config.yaml <<EOF
host: "127.0.0.1"
port: 8317
auth-dir: "/var/lib/cliproxyapi/auth"
api-keys:
  - "sk-$key"
remote-management:
  allow-remote: false
  secret-key: ""
  disable-control-panel: true
EOF
chown cliproxyapi:cliproxyapi /var/lib/cliproxyapi/config.yaml
install -m 0644 "$self"/config/cliproxyapi.service /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now cliproxyapi.service
if ! id cliproxy-gateway >/dev/null 2>&1; then
  useradd --system --user-group --no-create-home --shell /usr/sbin/nologin cliproxy-gateway
fi
[[ $(id -Gn cliproxy-gateway) == cliproxy-gateway ]]
install -m 0644 "$self"/config/cliproxy-gateway.conf /etc/devbox/
install -m 0644 "$self"/config/cliproxy-gateway.service /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now cliproxy-gateway.service
echo 'Staged locally without live proxy credentials or published routes.'
