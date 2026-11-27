# UniFi OS Server im Podman-Container

Mit diesem Repo baust du ein Podman-Image aus dem **offiziellen Ubiquiti-Installer**.
Der Installer bringt intern selbst ein Podman-Image mit (`image.tar`). Dieses wird
extrahiert und mit einem Entrypoint versehen, der systemd startet.

> Inoffiziell. Ubiquiti unterstützt UniFi OS Server nur über den eigenen Installer.

## Schnellstart

```sh
# macOS: Podman-VM starten (einmalig, falls nicht aktiv)
podman machine start

./build.sh                          # neueste Version, passende Architektur
UOS_SYSTEM_IP=192.168.1.10 ./run.sh # IP, unter der die Geräte den Host erreichen
```

Web-UI: <https://localhost:11443>. Der erste Start dauert einige Minuten.

## Dateien

| Datei | Zweck |
|---|---|
| `Containerfile` | Lädt den Installer, extrahiert das rootfs, baut ein `FROM scratch`-Image |
| `uos-entrypoint.sh` | UUID, Versions-Metadaten, `eth0`, Verzeichnisse, `system_ip`, danach `/sbin/init` |
| `build.sh` | Fragt die neueste Version bei `fw-update.ubnt.com` ab und baut damit |
| `run.sh` | `podman run` mit allen Ports und Volumes |
| `unifi-os-server.container` | Quadlet für den Autostart auf Linux-Hosts |

## Wichtige Optionen

- `--systemd=always`: Podman mountet `/run`, `/tmp` und cgroups passend für systemd als PID 1.
- `NET_ADMIN`, `NET_RAW`: nötig für das `eth0`-Alias und für Netzwerkfunktionen.
- Persistenz liegt in den Named Volumes `uos-*` (`podman volume ls`).

## Ports

| Host | Container | Zweck |
|---|---|---|
| 11443/tcp | 443 | Web-UI |
| 8080/tcp | 8080 | Geräte-Inform (**Pflicht**) |
| 3478/udp | 3478 | STUN (**Pflicht**) |
| 10003/udp | 10003 | Geräte-Discovery (nur L2) |
| 8443, 8444, 6789, 8880-8882 | gleich | API, Hotspot-Portal, Speedtest |
| 5671/tcp | 5671 | AMQPS (RabbitMQ) |
| 9543/tcp | 9543 | Identity Hub |
| 28082/tcp | 28082 | UniFi Network (laut Installer-`portmap.json`) |
| 5514/udp | 5514 | Remote-Syslog |

## Hinweise für macOS

Podman läuft auf dem Mac in einer VM, deshalb funktioniert die L2-Discovery nicht.
Geräte musst du per SSH adoptieren:

```sh
ssh ubnt@<geraet-ip>   # Passwort: ubnt
set-inform http://<mac-ip>:8080/inform
```

Für den Dauerbetrieb ist ein Linux-Host besser. Dort kannst du mit dem Quadlet
und notfalls mit `--network host` arbeiten, dann klappt auch die Discovery.

## Update

```sh
./build.sh && ./run.sh   # Volumes bleiben erhalten
```

Vorher ein Backup in der UniFi-Oberfläche anlegen.
