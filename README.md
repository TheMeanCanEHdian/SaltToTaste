# Salt to Taste

A self-hosted recipe manager. Your recipes are stored as a SQLite database
with every recipe **auto-exported to hand-editable YAML**, so you keep a
durable, plain-text copy of your library while getting a fast, searchable,
multi-user web app on top of it.

Version 2 is a full rewrite: a **Dart Frog** backend serving a **Flutter**
web frontend, replacing the original Python/Flask app. It runs as a single
Docker container.

## Features

- **Recipes as YAML + SQLite.** SQLite is the runtime source of truth;
  every save writes a canonical YAML file to the data directory. Edit
  those files by hand and a startup/rescan reconciliation picks the
  changes up (the file wins on a clean edit; conflicts are preserved as
  `.conflict-<timestamp>.yaml`, never silently lost).
- **Structured recipes.** Grouped ingredients (with the verbatim line
  preserved), numbered steps, subsections and technique blocks, prep/cook
  times, servings, tags, source, and background notes.
- **Search.** A query DSL — `title:`, `tag:`, `ingredient:`, `calories:<400`,
  quoted phrases, `and`/`or` — compiled to SQLite FTS5.
- **Nutrition.** Per-serving USDA FoodData Central data with a classic FDA
  label and per-ingredient match transparency you can review and correct.
  (Free API key from [api.data.gov](https://api.data.gov/signup); one per
  server.)
- **Multi-user.** Admin (full access) and member (read + personal
  favorites/notes) roles. First boot prints a one-time setup code to
  create the admin — no default credentials. Per-user API tokens (PATs,
  `read`/`full` scoped) for scripts and native apps.
- **Import.** Bring in a Recipe Extraction v1 corpus or a legacy
  SaltToTaste v0 data directory; the format is auto-detected.
- **Backups.** Automatic tar.gz snapshots (library + database) daily and
  before destructive operations, keeping the last 14. See
  [Restoring a backup](#restoring-a-backup).

## Quick start (Docker)

```sh
docker build -t salttotaste .
docker run -d --name salttotaste -p 8080:8080 -v salt-data:/data salttotaste
```

The server's stderr carries a stack for each request the HTTP framework
rejects before the app runs (a malformed request target, `OPTIONS *`), so cap
the container log: `--log-opt max-size=10m --log-opt max-file=3` (or the
compose `logging:` options).

Then read the one-time setup code from the logs and open the app:

```sh
docker logs salttotaste | grep 'setup code'
# open http://localhost:8080 and create the admin account
```

> `/data` must be a **local filesystem** — SQLite's WAL is unsafe on
> NFS/SMB shares.

### Importing your recipes

Mount a folder of recipe sources into the container's import directory,
then import it from **Settings → Import**:

```sh
docker run -d -p 8080:8080 -v salt-data:/data \
  -v "/path/to/recipes:/data/import:ro" salttotaste
```

Run behind a TLS reverse proxy (Caddy/Traefik/nginx) and set
`TRUST_PROXY=true` so secure cookies are detected via `X-Forwarded-Proto`, and
`TRUSTED_PROXIES` to name the proxy. **Use the address your proxy actually
has**: `172.17.0.0/16` is the *default* Docker bridge, and a stack brought up
with `docker compose` gets a user-defined bridge at `172.18.0.0/16` or higher
instead — `docker inspect <proxy-container> | grep IPAddress` prints the
address it really has.

`TRUST_PROXY` on its own now trusts nobody, and the server says so at boot.
That is deliberate: it used to believe `X-Forwarded-For` from whoever
connected, so anyone who could reach the port got a fresh rate-limit bucket per
request just by inventing the header. A forwarded header only means anything
coming from the hop that appends it; leaving it unchecked cost the rate limit
entirely.

Getting `TRUSTED_PROXIES` wrong costs you **two** things, and neither is
visible in the app:

- every client behind the proxy shares one rate-limit bucket, because
  `X-Forwarded-For` is ignored and the proxy's own address is all that is left;
- **session cookies are issued without `Secure`**, because `X-Forwarded-Proto`
  is ignored too, so the server cannot tell the request arrived over TLS. A
  browser will then send a live session token over plaintext to that host.

A well-formed entry that simply matches nothing (the `172.17.0.0/16` case
above) passes every boot check. The server logs one `WARNING` naming the peer
the first time a forwarded header arrives from an address `TRUSTED_PROXIES`
does not cover, repeated at most hourly — check the log after wiring the proxy
up. Set `SECURE_COOKIES=true` to force `Secure` regardless.

## Configuration

All configuration is via environment variables:

| Variable | Default | Purpose |
|---|---|---|
| `PORT` | `8080` | HTTP listen port |
| `DATA_DIR` | `/data` | Database, YAML library, backups |
| `IMPORT_DIR` | `$DATA_DIR/import` | Allowlisted root for bulk imports |
| `LOG_LEVEL` | `INFO` | `ERROR` / `WARN` / `INFO` / `DEBUG` |
| `TRUST_PROXY` | `false` | Trust `X-Forwarded-*` from a reverse proxy. Inert on its own — set `TRUSTED_PROXIES` too |
| `TRUSTED_PROXIES` | — | Comma-separated peers allowed to set `X-Forwarded-*`: exact IPs (`10.0.0.5`, `::1`) or IPv4 CIDR (`172.17.0.0/16`, a Docker bridge) |
| `SECURE_COOKIES` | `false` | Always mark session cookies `Secure` |
| `SEARCH_WORKER_ISOLATES` | `1` | Background isolates running the FTS ranked search off the serving isolate; raise for more concurrent-search throughput, `0` runs it inline |
| `LOG_MAX_BYTES` | `4194304` | Rotation size of the admin log store's active file under `<data>/logs/`; `0` disables it. Persisted (survives restarts), one `.1` backup kept |
| `CONNECTION_IDLE_TIMEOUT_SECONDS` | `75` | Close a connection idle/stalled this long — bounds slowloris half-open sockets. Keep above the proxy's keep-alive; `0` disables |
| `TZ` | `UTC` | Container time zone |

The USDA FoodData Central API key is set in the app (Settings →
Nutrition), stored write-only — never in logs or the exported YAML.

## Restoring a backup

The app has no restore button. A backup (Settings → Library, or
`<data>/backups/`) is a `.tar.gz` of `salt.db` and the recipe files under
`library/`, by their paths from the data directory — and the images when it
was made with them. Restoring is unpacking it, with the server stopped:

```sh
cd <data>                              # the data directory (DATA_DIR)
rm -f salt.db salt.db-wal salt.db-shm  # the database and its write-ahead log
rm -rf library/*/recipes               # the recipe files; images stay
tar -xzf backups/<backup>.tar.gz
```

Then start the server. Everything saved after the backup is gone, so make a
backup of the current state first if it may be wanted back. Unpacking into
an empty directory works too; move `backups/` and each
`library/<source>/images/` across afterwards.

In Docker, stop the container and run the steps as the server's own user, in
a throwaway container on the same volume:
`docker run --rm -it -v salt-data:/data salttotaste sh`, then `cd /data`.
Files unpacked as root belong to root, and the server, which runs as user
1000, does not start on them;
`docker run --rm -u root -v salt-data:/data salttotaste chown -R 1000 /data/salt.db /data/library`
repairs it.

Do not unpack over the data directory as it stands: `tar` replaces files
and deletes none.

- A `salt.db-wal` left by a server that did not stop cleanly is read into
  the restored `salt.db`, which then holds later changes again or is
  damaged, and the server does not start on a damaged one.
- The file of a recipe created after the backup stays, and the next start
  adds that recipe back.

**Older backups.** A backup whose listing has `@LongLink` entries
(`tar -tzf <backup> | grep -c LongLink` prints more than 0) was written
before long file names were fixed: `tar` cuts its recipe files' names at
100 characters. Its `salt.db` is whole. Unpack that alone into an empty
directory (`tar -xzf <backup> -C <empty dir> salt.db`) and start the server
on it, which writes the recipe files again; then stop it, delete the
`backups/` folder that start made, and move the old `backups/` and the
images across as above.

## Development

This is a Dart [pub workspace](https://dart.dev/tools/pub/workspaces):

- `packages/salt_shared` — shared pure-Dart models, YAML codec, search DSL.
- `apps/server` — the Dart Frog backend (SQLite, API, YAML export).
- `apps/app` — the Flutter web frontend.

```sh
dart pub get                              # resolve the workspace
cd packages/salt_shared && dart test      # includes the corpus golden test
cd apps/server && dart test               # backend suite
cd apps/app && flutter test               # frontend suite

# run the app against the server, same-origin:
cd apps/app && flutter build web --release --no-web-resources-cdn
rm -rf ../server/public && cp -r build/web ../server/public
cd ../server && dart_frog build && DATA_DIR=.data dart build/bin/server.dart
# open http://localhost:8080/
```

## Documentation

- [`docs/API.md`](docs/API.md) — the full `/api/v1` reference.
- [`docs/PARITY.md`](docs/PARITY.md) — feature parity with the original app.
- [`docs/IMPLEMENTATION.md`](docs/IMPLEMENTATION.md) — build history and
  design decisions.

## License

See [`LICENSE`](LICENSE).
