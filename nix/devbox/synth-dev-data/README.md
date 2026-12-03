# Synth development databases

These containers are for development data only. MongoDB runs a single-node replica set on `127.0.0.1:27017`. Redis listens on `127.0.0.1:6379` and uses append-only persistence for job queues. Both services require credentials. Never publish either port or copy production data into this stack without approval.

## First setup on a fresh devbox

1. Apply the `synth@devbox` Home Manager profile. Run `nix/scripts/setup-rootless-docker synth-devbox` as an Ubuntu administrator, then start `docker.service` as `synth-devbox` with `systemctl --user enable --now docker.service`.
2. As `synth-devbox`, install the launcher and Compose files from this directory:

   ```bash
   conf="${XDG_CONFIG_HOME:-$HOME/.config}/synth-dev-data"
   install -d -m 0700 "$conf"
   install -D -m 0755 synth-dev-data "$HOME/.local/bin/synth-dev-data"
   install -m 0600 compose.yaml init-mongo.js "$conf/"
   (
     umask 077
     set -o noclobber
     printf 'MONGO_ROOT_PASSWORD=%s\nMONGO_APP_PASSWORD=%s\nMONGO_REPLICA_KEY=%s\nREDIS_PASSWORD=%s\n' \
       "$(openssl rand -hex 32)" "$(openssl rand -hex 32)" \
       "$(openssl rand -hex 48)" "$(openssl rand -hex 32)" > "$conf/stack.env"
   )
   ```

3. Run `~/.local/bin/synth-dev-data up -d`. Once `mongod` is running, initialize the replica set and application user. Then wait for both containers:

   ```bash
   ~/.local/bin/synth-dev-data exec -T mongo mongosh --quiet --nodb --file /dev/stdin < "$conf/init-mongo.js"
   ~/.local/bin/synth-dev-data up -d --wait
   ```

Use `MONGO_APP_PASSWORD` for MongoDB user and database `synth_dev` (`authSource=synth_dev`, `replicaSet=synth-dev`), and `REDIS_PASSWORD` for Redis. Keep app connection strings in a private local env file, not in Git or the Nix store. Do not regenerate `stack.env` when reusing the volumes: MongoDB initializes the root password on first startup only.

Use `~/.local/bin/synth-dev-data ps` to check status. Stopping or recreating containers preserves data. Do not use `down -v` unless you intend to delete it.
