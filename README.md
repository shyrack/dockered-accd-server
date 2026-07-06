# Dockered ACCD Server

Docker image for [`accd`](https://github.com/renaudallard/assettocorsa_competizione_server) — a clean-room, native Assetto Corsa Competizione dedicated server that runs directly on Linux with **no Wine, no Proton, and no Kunos binaries**.

Built on [Alpine Linux](https://alpinelinux.org/) and packaging the [`accd` server by renaudallard](https://github.com/renaudallard/assettocorsa_competizione_server).

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Build and Publish](https://github.com/shyrack/dockered-accd-server/actions/workflows/workflow.yaml/badge.svg)](https://github.com/shyrack/dockered-accd-server/actions/workflows/workflow.yaml)

## Table of Contents

- [Features](#features)
- [Quick Start](#quick-start)
- [Prerequisites](#prerequisites)
- [Installation](#installation)
  - [Build from Source](#build-from-source)
  - [Use Pre-built Image](#use-pre-built-image)
- [Running the Server](#running-the-server)
  - [Docker Compose (recommended)](#docker-compose-recommended)
  - [Docker CLI](#docker-cli)
- [Configuration](#configuration)
  - [First-Run Seeding](#first-run-seeding)
  - [Config Files](#config-files)
- [File Permissions](#file-permissions)
- [Ports and Networking](#ports-and-networking)
- [Healthcheck](#healthcheck)
- [Volumes](#volumes)
- [Admin Console](#admin-console)
- [Build Arguments](#build-arguments)
- [Stopping the Server](#stopping-the-server)
- [Viewing Logs](#viewing-logs)
- [Updating the Server](#updating-the-server)
- [CI/CD](#cicd)
- [Contributing](#contributing)
- [License](#license)

## Features

- Runs the native `accd` server directly on Linux — no Wine, no Proton, no Steam download required
- Self-contained Alpine image: the `accd` binary is downloaded and **SHA256-verified** at build time
- Config files are **seeded into a fresh named volume on first run**, then your edits are preserved
- Non-root user for improved security
- Built-in healthcheck via TCP connectivity to the game port
- Proper signal handling via `tini` and graceful shutdown via `SIGTERM`
- Pre-built images published to GitHub Container Registry

## Quick Start

```sh
docker compose up -d
```

On first start the container seeds default config into the `accd-data` volume (at `/app/cfg/`). Edit those files (see [Configuration](#configuration)) and restart to apply your changes.

## Prerequisites

- **Docker** 21.05+ (with the Compose plugin for the recommended flow)

That's it. Unlike the Windows/Proton approach, there is **no SteamCMD step** — the `accd` binary ships inside the image.

## Installation

### Build from Source

Build the image, optionally passing your host user's UID and GID (only relevant if you switch to a host bind mount — see [File Permissions](#file-permissions)):

```sh
docker build --build-arg UID=$(id -u) --build-arg GID=$(id -g) -t accd-server .
```

If you skip `--build-arg`, the container user defaults to UID 1000. See [File Permissions](#file-permissions) for details.

### Use Pre-built Image

Pre-built images are published to `ghcr.io` on every tagged release. Pull the image instead of building:

```sh
docker pull ghcr.io/shyrack/dockered-accd-server:0
```

Replace `:0` with the latest major version tag (see [GitHub Packages](https://github.com/shyrack/dockered-accd-server/pkgs/container/dockered-accd-server) for available tags).

Pre-built images use the default UID 1000. This matches the `accd-data` named volume out of the box; it only matters if you switch to a host bind mount (see [File Permissions](#file-permissions)).

## Running the Server

### Docker Compose (recommended)

```sh
docker compose up -d
```

The included `docker-compose.yaml`:

```yaml
services:
  accd:
    build:
      context: .
      args:
        UID: ${UID:-1000}
        GID: ${GID:-1000}
    image: accd-server
    container_name: accd-server
    restart: unless-stopped
    stop_grace_period: 30s
    ports:
      - "9232:9232/tcp"
      - "9231:9231/udp"
      - "8999:8999/udp"
    volumes:
      - accd-data:/app

volumes:
  accd-data:
```

By default config and results live in the Docker-managed named volume `accd-data`, which is owned by the container user out of the box — so first-run seeding always works without any host `chown`. The `build.args` pass your host user's UID/GID to the image, which only matters if you switch to a host bind mount.

To use the pre-built image instead of building, remove the `build:` section and set `image: ghcr.io/shyrack/dockered-accd-server:0`.

### Docker CLI

```sh
docker run -d \
  --name accd-server \
  --restart unless-stopped \
  -v accd-data:/app \
  -p 9232:9232/tcp \
  -p 9231:9231/udp \
  -p 8999:8999/udp \
  accd-server
```

This uses a Docker-managed named volume (`accd-data`) that is owned by the container user, so seeding works regardless of your host UID. If you prefer to edit config directly on the host, use a bind mount instead and read [File Permissions](#file-permissions) first:

```sh
mkdir -p data && sudo chown -R 1000:1000 data
docker run -d --name accd-server -v "$(pwd)/data:/app" \
  -p 9232:9232/tcp -p 9231:9231/udp -p 8999:8999/udp accd-server
```

## Configuration

`accd` reads JSON config from a `cfg/` directory. In this image the working directory is `/app`, so config lives at `/app/cfg/` and results are written to `/app/results/`. Both live on the mounted volume (`accd-data` by default), so they persist across restarts and image updates.

### First-Run Seeding

The image ships default config baked in at `/app/cfg/`. When you mount `/app` as a **fresh (empty) named volume**, Docker initialises that volume with the image contents — so the defaults appear automatically on first run. On every later start your existing (edited) files are kept as-is:

```
/app/                   # the mounted volume (accd-data)
├── bin/accd            # the server executable (the container entrypoint)
├── cfg/                # seeded on first run, then your edits are kept
│   ├── configuration.json
│   ├── settings.json
│   └── event.json
└── results/            # session result JSON written here
```

To customise when using the default named volume: start once so defaults are seeded, then edit in place. For a quick edit you can copy a file out, edit it, and copy it back:

```sh
docker cp accd-server:/app/cfg/settings.json ./settings.json
# edit ./settings.json
docker cp ./settings.json accd-server:/app/cfg/settings.json
docker restart accd-server
```

> **Note:** volume seeding only applies to fresh **named volumes**. A **host bind mount** is _not_ auto-seeded (Docker never copies image content into a bind mount). For a bind mount, copy the defaults from the repo's `cfg-default/` directory (or `docker cp` them out of a container) into your mount before first start — see [File Permissions](#file-permissions). Existing files are never overwritten.

`accd` accepts both plain UTF-8 and the UTF-16 LE (BOM) format that the stock Kunos tool writes — detection is automatic. So you can also drop in stock Kunos config files unchanged.

### Config Files

| File                 | Purpose                                                                                  |
| -------------------- | ---------------------------------------------------------------------------------------- |
| `configuration.json` | Network: `udpPort`, `tcpPort`, `maxConnections`, `registerToLobby`                       |
| `settings.json`      | Identity/policy: `serverName`, passwords, `maxCarSlots`, rating gates                    |
| `event.json`         | Track, weather, and the P/Q/R session schedule                                           |
| `entrylist.json`     | _(optional)_ pre-assigned slots; with `forceEntryList: 1` only listed Steam IDs may join |
| `weatherRules.json`  | _(optional)_ weekend-weather constraints                                                 |
| `banlist.txt`        | written by `/ban`, persists across restarts                                              |

See the [upstream README](https://github.com/renaudallard/assettocorsa_competizione_server#configuration-files) for the full field reference. If you change `udpPort`/`tcpPort` in `configuration.json`, update the port mappings to match (note the fixed UDP discovery port `8999`).

## File Permissions

By default this image uses a Docker-managed named volume (`accd-data`). The image `chown`s `/app` to the container user at build time, so the volume is initialised with correct ownership and first-run seeding works with **no host setup required**.

Permissions only become relevant if you switch to a **host bind mount** (`-v "$(pwd)/data:/app"`). The container runs as a non-root user (UID/GID `1000` by default), and Docker creates a missing bind-mount source directory owned by `root`, which the container user cannot write. So before first start you must create the directory and give it to UID 1000:

```sh
mkdir -p data
sudo chown -R 1000:1000 ./data
```

Alternatively, build the image with your own UID/GID so the container user matches your host user (then `chown` to your own UID):

```sh
UID=$(id -u) GID=$(id -g) docker compose build --no-cache
mkdir -p data && sudo chown -R "$(id -u):$(id -g)" ./data
```

## Ports and Networking

| Port | Protocol | Purpose                                                                                 |
| ---- | -------- | --------------------------------------------------------------------------------------- |
| 9232 | TCP      | Game connection (handshake, chat, session data) **and** SMPR monitoring — same listener |
| 9231 | UDP      | Car telemetry (position, inputs, timing)                                                |
| 8999 | UDP      | LAN discovery (fixed by the ACC protocol; required for in-game "find")                  |

`9232`/`9231` are configurable in `configuration.json`; UDP `8999` is fixed. All three must be reachable for a fully functional public/LAN server.

## Healthcheck

The container runs a healthcheck every 30 seconds that verifies `accd` is listening on the game port (`9232`) via a TCP connect check (`nc -z`). It allows a 15-second startup grace period and requires 3 consecutive failures before marking the container unhealthy.

Check health with:

```sh
docker inspect --format='{{json .State.Health}}' accd-server | jq
```

## Volumes

| Path   | Purpose                                                                          |
| ------ | -------------------------------------------------------------------------------- |
| `/app` | Server working directory — holds `bin/accd` (executable), `cfg/` (config) and `results/` (session output) |

By default this maps to the Docker-managed named volume `accd-data` (inspect it with `docker volume inspect accd-data`). Swap it for a host bind mount (`./data:/app`) if you want to edit config directly on the host — see [File Permissions](#file-permissions) for the required ownership setup.

## Admin Console

`accd` exposes an interactive admin console when its stdin is a TTY. To use it, run the container with an allocated TTY and interactive stdin:

```sh
docker run -it --name accd-server \
  -v accd-data:/app \
  -p 9232:9232/tcp -p 9231:9231/udp -p 8999:8999/udp \
  accd-server
```

Then type `help` for the command list (`status`, `kick`, `ban`, `next`, `track`, ...). When stdin is not a TTY (the default detached/Compose setup) the server runs headless; all admin commands remain available in-game via `/admin <password>`.

## Build Arguments

| Argument       | Default  | Description                                                            |
| -------------- | -------- | ---------------------------------------------------------------------- |
| `UID`          | `1000`   | UID of the container user. Set to `$(id -u)` to match your host user.  |
| `GID`          | `1000`   | GID of the container user. Set to `$(id -g)` to match your host group. |
| `ACCD_VERSION` | (pinned) | `accd` release version downloaded at build time.                       |
| `ACCD_SHA256`  | (pinned) | SHA256 checksum of the `accd` tarball for supply-chain verification.   |

## Stopping the Server

The container is configured with `STOPSIGNAL SIGTERM`. To stop gracefully:

```sh
docker stop accd-server
```

Tini (`ENTRYPOINT`) forwards signals to `accd`, ensuring a clean shutdown.

## Viewing Logs

```sh
docker logs -f accd-server
```

## Updating the Server

To update `accd`, bump `ACCD_VERSION` (and `ACCD_SHA256`) in the `Dockerfile` and rebuild:

```sh
docker compose build --no-cache && docker compose up -d
```

If using a pre-built image, pull the latest version instead:

```sh
docker pull ghcr.io/shyrack/dockered-accd-server:0
docker compose up -d
```

Your config and results in the `accd-data` volume are untouched by updates.

## CI/CD

This repository includes a GitHub Actions workflow (`.github/workflows/workflow.yaml`) that builds and publishes the Docker image to `ghcr.io` on every tag matching `releases/*`. The workflow:

- Builds for `linux/amd64`
- Tags images with SemVer (`0.0.1`, `0.0`, `0`) and Git SHA
- Verifies the `accd` download against a pinned SHA256 checksum (in the Dockerfile)
- Scans the image for CRITICAL and HIGH vulnerabilities with Trivy and uploads results to GitHub Security

Manual dispatches are also supported via `workflow_dispatch`.

## Contributing

Contributions are welcome. Please open an issue or pull request on [GitHub](https://github.com/shyrack/dockered-accd-server).

## License

This project (the Docker packaging) is licensed under the MIT License. See [LICENSE](LICENSE) for details.

The bundled `accd` server is an independent project by Renaud Allard, distributed under the BSD-2-Clause license. You must own a legitimate copy of Assetto Corsa Competizione on Steam to use it.
