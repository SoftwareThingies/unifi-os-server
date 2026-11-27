#!/bin/bash
# Prepares the environment that the UniFi OS installer would otherwise set up
# on the host, then starts systemd as PID 1.

log() { echo "[uos-entrypoint] $*"; }

# systemd reads $container to detect the container manager. Podman sets it
# itself; Docker does not, so default to "docker".
export container="${container:-docker}"

mkdir -p /data /var/lib/unifi

# --- Persistent device UUID (UniFi OS expects a v5 UUID) ------------------
if [ ! -f /data/uos_uuid ]; then
    if [ -n "${UOS_UUID:-}" ]; then
        log "Using provided UOS_UUID=$UOS_UUID"
    else
        UOS_UUID=$(sed 's/./5/15' /proc/sys/kernel/random/uuid)
        log "Generating new UOS_UUID=$UOS_UUID"
    fi
    echo "$UOS_UUID" > /data/uos_uuid
fi

# --- Platform/version metadata -------------------------------------------
case "$(dpkg --print-architecture)" in
    amd64) FIRMWARE_PLATFORM=linux-x64 ;;
    arm64) FIRMWARE_PLATFORM=linux-arm64 ;;
    *) log "Unknown architecture: $(dpkg --print-architecture)"; exit 1 ;;
esac
echo "$FIRMWARE_PLATFORM" > /usr/lib/platform
echo "$PRODUCT_NAME"      > /usr/lib/product_name
echo "$APP_MODEL"         > /usr/lib/app_model
echo "$APP_MODEL.0000000.$APP_VERSION.0000000.000000.0000" > /usr/lib/version
log "$PRODUCT_NAME $APP_VERSION ($FIRMWARE_PLATFORM)"

# --- Ensure eth0 exists ---------------------------------------------------
# UniFi OS expects an interface named eth0. Podman/pasta often copies the
# host interface name (e.g. enp0s1), so create a macvlan alias if needed.
if [ ! -e /sys/class/net/eth0 ]; then
    PARENT_IF=$(ip route show default 2>/dev/null | awk '/default/ {for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}')
    if [ -n "$PARENT_IF" ] && ip link add name eth0 link "$PARENT_IF" type macvlan 2>/dev/null; then
        ip link set eth0 up
        log "Created eth0 as macvlan alias of $PARENT_IF"
    else
        log "WARNING: eth0 is missing and could not be created (NET_ADMIN/macvlan?)"
    fi
fi

# --- Log and data directories --------------------------------------------
ensure_dir() {
    [ -d "$1" ] || { mkdir -p "$1"; chown "$2" "$1"; chmod 755 "$1"; }
}
ensure_dir /var/log/nginx    nginx:nginx
ensure_dir /var/log/mongodb  mongodb:mongodb
ensure_dir /var/log/rabbitmq rabbitmq:rabbitmq
mkdir -p /var/lib/mongodb && chown -R mongodb:mongodb /var/lib/mongodb

# Network 10.6.77 and later expect unifi-mongodb.service
if [ ! -e /etc/systemd/system/unifi-mongodb.service ] && [ -f /lib/systemd/system/mongodb.service ]; then
    ln -s /lib/systemd/system/mongodb.service /etc/systemd/system/unifi-mongodb.service
fi

# --- Inform address for devices ------------------------------------------
PROPS=/var/lib/unifi/system.properties
if [ -n "${UOS_SYSTEM_IP:-}" ]; then
    log "system_ip=$UOS_SYSTEM_IP"
    if grep -q '^system_ip=' "$PROPS" 2>/dev/null; then
        sed -i "s|^system_ip=.*|system_ip=$UOS_SYSTEM_IP|" "$PROPS"
    else
        echo "system_ip=$UOS_SYSTEM_IP" >> "$PROPS"
    fi
else
    log "WARNING: UOS_SYSTEM_IP not set – devices will not know a reachable inform address"
fi

log "Starting systemd"
exec /sbin/init
