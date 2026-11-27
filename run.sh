#!/usr/bin/env bash
# Starts UniFi OS Server with Docker (default) or Podman.
#
#   UOS_SYSTEM_IP=192.168.1.10 ./run.sh
#   ENGINE=podman UOS_SYSTEM_IP=192.168.1.10 ./run.sh
#
# UOS_SYSTEM_IP = IP/hostname at which your UniFi devices reach this machine
# (inform address). On a Mac: the Mac's LAN IP.
set -euo pipefail

ENGINE="${ENGINE:-docker}"
IMAGE="${IMAGE:-localhost/unifi-os-server:latest}"
NAME="${NAME:-unifi-os-server}"

case "$ENGINE" in
    docker|podman) ;;
    *) echo "Unsupported ENGINE=$ENGINE (use docker or podman)" >&2; exit 1 ;;
esac
"$ENGINE" info >/dev/null 2>&1 || { echo "$ENGINE is not running (Docker Desktop started? podman machine start?)" >&2; exit 1; }

if [ -z "${UOS_SYSTEM_IP:-}" ]; then
    # Try to detect it automatically (macOS / Linux)
    UOS_SYSTEM_IP=$(ipconfig getifaddr en0 2>/dev/null || hostname -I 2>/dev/null | awk '{print $1}' || true)
    [ -n "$UOS_SYSTEM_IP" ] || { echo "Please set UOS_SYSTEM_IP" >&2; exit 1; }
    echo "UOS_SYSTEM_IP detected automatically: $UOS_SYSTEM_IP"
fi

# Both engines publish the same host ports, so only one container can run.
for other in docker podman; do
    [ "$other" = "$ENGINE" ] && continue
    command -v "$other" >/dev/null || continue
    if "$other" ps --format '{{.Names}}' 2>/dev/null | grep -qx "$NAME"; then
        echo "WARNING: '$NAME' is also running under $other and blocks the ports." >&2
        echo "         Stop it first: $other stop $NAME" >&2
        exit 1
    fi
done

# systemd as PID 1 needs engine-specific options
case "$ENGINE" in
    podman)
        # Podman mounts /run, /tmp and cgroups for systemd by itself
        ENGINE_ARGS=(--systemd=always)
        ;;
    docker)
        # Docker needs tmpfs mounts and a writable cgroup tree for systemd
        ENGINE_ARGS=(
            --cgroupns=host
            -v /sys/fs/cgroup:/sys/fs/cgroup:rw
            --tmpfs /run
            --tmpfs /run/lock
            --tmpfs /tmp
        )
        ;;
esac

"$ENGINE" rm -f "$NAME" >/dev/null 2>&1 || true

"$ENGINE" run -d \
    --name "$NAME" \
    --hostname unifi-os-server \
    "${ENGINE_ARGS[@]}" \
    --cap-add NET_ADMIN \
    --cap-add NET_RAW \
    --tmpfs /var/lib/journal \
    --tmpfs /var/opt/unifi/tmp:size=64m \
    --add-host host.docker.internal:host-gateway \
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
echo "Container is running ($ENGINE). The first start takes a few minutes."
echo "Logs:   $ENGINE logs -f $NAME   or  $ENGINE exec -it $NAME journalctl -f"
echo "Web UI: https://localhost:11443"
