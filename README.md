# UniFi OS Server in a Podman container

This repo builds a Podman image from the **official Ubiquiti installer**.
The installer ships its own Podman image internally (`image.tar`). That image is
extracted and given an entrypoint that starts systemd.

> Unofficial. Ubiquiti only supports UniFi OS Server through its own installer.

## Quick start

```sh
# macOS: start the Podman VM (once, if it isn't running)
podman machine start

./build.sh                          # latest version, matching architecture
UOS_SYSTEM_IP=192.168.1.10 ./run.sh # IP at which your devices reach the host
```

Web UI: <https://localhost:11443>. The first start takes a few minutes.

## Files

| File | Purpose |
|---|---|
| `Containerfile` | Downloads the installer, extracts the rootfs, builds a `FROM scratch` image |
| `uos-entrypoint.sh` | UUID, version metadata, `eth0`, directories, `system_ip`, then `/sbin/init` |
| `build.sh` | Looks up the latest version at `fw-update.ubnt.com` and builds it |
| `run.sh` | `podman run` with all ports and volumes |
| `unifi-os-server.container` | Quadlet for autostart on Linux hosts |

## Key options

- `--systemd=always`: Podman mounts `/run`, `/tmp` and cgroups as systemd expects when running as PID 1.
- `NET_ADMIN`, `NET_RAW`: required for the `eth0` alias and for network features.
- Persistent data lives in the named volumes `uos-*` (`podman volume ls`).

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

## Notes for macOS

On a Mac, Podman runs inside a VM, so L2 discovery does not work.
Adopt devices over SSH instead:

```sh
ssh ubnt@<device-ip>   # password: ubnt
set-inform http://<mac-ip>:8080/inform
```

For long-term use, a Linux host is the better choice. There you can use the
Quadlet and, if needed, `--network host`, which also makes discovery work.

## Updating

```sh
./build.sh && ./run.sh   # volumes are preserved
```

Create a backup in the UniFi UI first.
