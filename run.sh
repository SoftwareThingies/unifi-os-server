#!/usr/bin/env bash
# Startet UniFi OS Server mit Podman.
#
#   UOS_SYSTEM_IP=192.168.1.10 ./run.sh
#
# UOS_SYSTEM_IP = IP/Hostname, unter der deine UniFi-Geräte diesen Rechner
# erreichen (Inform-Adresse). Auf dem Mac: die LAN-IP des Macs.
set -euo pipefail

IMAGE="${IMAGE:-localhost/unifi-os-server:latest}"
NAME="${NAME:-unifi-os-server}"

if [ -z "${UOS_SYSTEM_IP:-}" ]; then
    # Versuch einer automatischen Erkennung (macOS / Linux)
    UOS_SYSTEM_IP=$(ipconfig getifaddr en0 2>/dev/null || hostname -I 2>/dev/null | awk '{print $1}' || true)
    [ -n "$UOS_SYSTEM_IP" ] || { echo "Bitte UOS_SYSTEM_IP setzen" >&2; exit 1; }
    echo "UOS_SYSTEM_IP automatisch erkannt: $UOS_SYSTEM_IP"
fi

podman rm -f "$NAME" >/dev/null 2>&1 || true

podman run -d \
    --name "$NAME" \
    --hostname unifi-os-server \
    --systemd=always \
    --cap-add NET_ADMIN \
    --cap-add NET_RAW \
    --tmpfs /var/lib/journal \
    --tmpfs /var/opt/unifi/tmp:size=64m \
    --add-host host.containers.internal:host-gateway \
    -e UOS_SYSTEM_IP="$UOS_SYSTEM_IP" \
    -e TZ="${TZ:-Europe/Berlin}" \
    -v uos-persistent:/persistent \
    -v uos-data:/data \
    -v uos-srv:/srv \
    -v uos-log:/var/log \
    -v uos-unifi:/var/lib/unifi \
    -v uos-mongodb:/var/lib/mongodb \
    -v uos-rabbitmq-ssl:/etc/rabbitmq/ssl \
    -p 11443:443 \
    -p 8080:8080 \
    -p 8443:8443 \
    -p 8444:8444 \
    -p 6789:6789 \
    -p 5671:5671 \
    -p 9543:9543 \
    -p 28082:28082 \
    -p 3478:3478/udp \
    -p 5514:5514/udp \
    -p 10003:10003/udp \
    -p 8880-8882:8880-8882 \
    --restart unless-stopped \
    "$IMAGE"

echo
echo "Container läuft. Erster Start dauert einige Minuten."
echo "Logs:   podman logs -f $NAME   bzw.  podman exec -it $NAME journalctl -f"
echo "Web-UI: https://localhost:11443"
