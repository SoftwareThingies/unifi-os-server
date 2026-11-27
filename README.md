# UniFi OS Server in a container (Docker or Podman)

This repo builds a container image from the **official Ubiquiti installer**.
The installer ships its own container image internally (`image.tar`). That image is
extracted and given an entrypoint that starts systemd.

**Docker is the default.** Podman works the same way via `ENGINE=podman`.

> Unofficial. Ubiquiti only supports UniFi OS Server through its own installer.

## Requirements

- **Docker** (Docker Desktop on macOS/Windows, Docker Engine on Linux) with BuildKit,
  **or** **Podman** (on macOS: `podman machine`)
- `curl` and `jq` on the host (used by `build.sh` to look up the latest version)
- About 2 GB of disk space for the image, plus room for the data volumes

## Quick start with Docker (default)

```sh
# macOS: start Docker Desktop first

./build.sh                            # build the latest version for your architecture
UOS_SYSTEM_IP=192.168.1.10 ./run.sh   # IP at which your devices reach the host
```

Or with Docker Compose instead of `run.sh`:

```sh
./build.sh
UOS_SYSTEM_IP=192.168.1.10 docker compose up -d
```

Web UI: <https://localhost:11443>. The first start takes a few minutes.

## Quick start with Podman

```sh
# macOS: start the Podman VM first (once, if it isn't running)
podman machine start

ENGINE=podman ./build.sh
ENGINE=podman UOS_SYSTEM_IP=192.168.1.10 ./run.sh
```

## Day-to-day commands

| Task | Docker | Podman |
|---|---|---|
| Follow container logs | `docker logs -f unifi-os-server` | `podman logs -f unifi-os-server` |
| Follow systemd journal | `docker exec -it unifi-os-server journalctl -f` | `podman exec -it unifi-os-server journalctl -f` |
| Check boot state | `docker exec unifi-os-server systemctl is-system-running` | `podman exec unifi-os-server systemctl is-system-running` |
| Shell inside | `docker exec -it unifi-os-server bash` | `podman exec -it unifi-os-server bash` |
| Stop | `docker stop unifi-os-server` | `podman stop unifi-os-server` |
| Start again | `docker start unifi-os-server` | `podman start unifi-os-server` |
| Remove container (keeps data) | `docker rm -f unifi-os-server` | `podman rm -f unifi-os-server` |
| List data volumes | `docker volume ls --filter name=uos-` | `podman volume ls --filter name=uos-` |

With Compose: `docker compose logs -f`, `docker compose stop`, `docker compose down`
(`down` keeps the volumes; `down -v` **deletes** them). Always pass `UOS_SYSTEM_IP`
to `docker compose up`; without it, devices get no reachable inform address.

## Configuration

Environment variables for `build.sh` and `run.sh`:

| Variable | Default | Used by | Meaning |
|---|---|---|---|
| `ENGINE` | `docker` | both | `docker` or `podman` |
| `UOS_SYSTEM_IP` | auto-detected | `run.sh` | Inform address your devices use to reach the server |
| `TZ` | `Europe/Berlin` | `run.sh` | Time zone inside the container |
| `ARCH` | host architecture | `build.sh` | `amd64` or `arm64` |
| `UOS_VERSION`, `INSTALLER_URL` | latest release | `build.sh` | Pin a specific installer version |
| `IMAGE` | `localhost/unifi-os-server` | both | Image name |
| `NAME` | `unifi-os-server` | `run.sh` | Container name |

`run.sh` tries to detect `UOS_SYSTEM_IP` from `en0` (macOS) or `hostname -I` (Linux).
Check the detected value: if it isn't the LAN IP your devices can reach, set it explicitly.

## Files

| File | Purpose |
|---|---|
| `Containerfile` | Downloads the installer, extracts the rootfs, builds a `FROM scratch` image |
| `uos-entrypoint.sh` | UUID, version metadata, `eth0`, directories, `system_ip`, then `/sbin/init` |
| `build.sh` | Looks up the latest version at `fw-update.ubnt.com` and builds it |
| `run.sh` | `docker run` / `podman run` with all ports and volumes |
| `docker-compose.yml` | Docker Compose alternative to `run.sh` |
| `unifi-os-server.container` | Podman Quadlet for autostart on Linux hosts |

## How systemd runs in the container

UniFi OS needs systemd as PID 1. The engines need different options for that:

- **Docker:** `--cgroupns=host`, a writable `/sys/fs/cgroup` mount, and tmpfs mounts
  for `/run`, `/run/lock` and `/tmp`. No `--privileged` is needed.
- **Podman:** `--systemd=always` sets up `/run`, `/tmp` and cgroups automatically.
- **Both:** `NET_ADMIN` and `NET_RAW` for the `eth0` alias and network features.

The image is the same for both engines; the entrypoint sets `container=docker`
unless Podman has already set `container=podman`.

## Ports

| Host | Container | Purpose |
|---|---|---|
| 11443/tcp | 443 | Web UI |
| 8080/tcp | 8080 | Device inform (**required**) |
| 3478/udp | 3478 | STUN (**required**) |
| 10003/udp | 10003 | Device discovery (L2 only) |
| 8443, 8444, 6789, 8880-8882 | same | API, hotspot portal, speed test |
| 5671/tcp | 5671 | AMQPS (RabbitMQ) |
| 9543/tcp | 9543 | Identity Hub |
| 28082/tcp | 28082 | UniFi Network (per the installer's `portmap.json`) |
| 5514/udp | 5514 | Remote syslog |

Only one container can use these ports at a time. `run.sh` refuses to start if a
container with the same name is already running under the other engine.

## Data

Persistent data lives in the named volumes `uos-*`. Docker and Podman keep
**separate** volumes, so switching engines starts with an empty setup. To move
an installation, create a backup in the UniFi UI and restore it on the new one.

## Notes for macOS

Docker Desktop and Podman both run containers inside a VM on a Mac, so L2
discovery does not work. Adopt devices over SSH instead:

```sh
ssh ubnt@<device-ip>   # password: ubnt
set-inform http://<mac-ip>:8080/inform
```

For long-term use, a Linux host is the better choice. There you can use the
Quadlet (Podman) or Compose (Docker) for autostart and, if needed, host
networking, which also makes discovery work.

## Updating

Create a backup in the UniFi UI first, then:

```sh
./build.sh && ./run.sh                             # Docker; volumes are preserved
./build.sh && docker compose up -d                 # Docker Compose
ENGINE=podman ./build.sh && ENGINE=podman ./run.sh # Podman
```
