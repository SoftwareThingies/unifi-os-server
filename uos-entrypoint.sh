#!/bin/bash
# Bereitet die Umgebung vor, die der UniFi-OS-Installer sonst auf dem Host
# einrichtet, und startet anschließend systemd als PID 1.

log() { echo "[uos-entrypoint] $*"; }

mkdir -p /data /var/lib/unifi

# --- Persistente Geräte-UUID (UniFi OS erwartet eine v5-UUID) --------------
if [ ! -f /data/uos_uuid ]; then
    if [ -n "${UOS_UUID:-}" ]; then
        log "Verwende vorgegebene UOS_UUID=$UOS_UUID"
    else
        UOS_UUID=$(sed 's/./5/15' /proc/sys/kernel/random/uuid)
        log "Erzeuge neue UOS_UUID=$UOS_UUID"
    fi
    echo "$UOS_UUID" > /data/uos_uuid
fi

# --- Plattform/Versions-Metadaten -----------------------------------------
case "$(dpkg --print-architecture)" in
    amd64) FIRMWARE_PLATFORM=linux-x64 ;;
    arm64) FIRMWARE_PLATFORM=linux-arm64 ;;
    *) log "Unbekannte Architektur: $(dpkg --print-architecture)"; exit 1 ;;
esac
echo "$FIRMWARE_PLATFORM" > /usr/lib/platform
echo "$PRODUCT_NAME"      > /usr/lib/product_name
echo "$APP_MODEL"         > /usr/lib/app_model
echo "$APP_MODEL.0000000.$APP_VERSION.0000000.000000.0000" > /usr/lib/version
log "$PRODUCT_NAME $APP_VERSION ($FIRMWARE_PLATFORM)"

# --- eth0 sicherstellen ----------------------------------------------------
# UniFi OS erwartet ein Interface namens eth0. Podman/pasta übernimmt oft den
# Namen des Host-Interfaces (z. B. enp0s1), daher ggf. ein macvlan-Alias.
if [ ! -e /sys/class/net/eth0 ]; then
    PARENT_IF=$(ip route show default 2>/dev/null | awk '/default/ {for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}')
    if [ -n "$PARENT_IF" ] && ip link add name eth0 link "$PARENT_IF" type macvlan 2>/dev/null; then
        ip link set eth0 up
        log "eth0 als macvlan-Alias von $PARENT_IF angelegt"
    else
        log "WARNUNG: eth0 fehlt und konnte nicht angelegt werden (NET_ADMIN/macvlan?)"
    fi
fi

# --- Log- und Datenverzeichnisse ------------------------------------------
ensure_dir() {
    [ -d "$1" ] || { mkdir -p "$1"; chown "$2" "$1"; chmod 755 "$1"; }
}
ensure_dir /var/log/nginx    nginx:nginx
ensure_dir /var/log/mongodb  mongodb:mongodb
ensure_dir /var/log/rabbitmq rabbitmq:rabbitmq
mkdir -p /var/lib/mongodb && chown -R mongodb:mongodb /var/lib/mongodb

# Ab Network 10.6.77 wird unifi-mongodb.service erwartet
if [ ! -e /etc/systemd/system/unifi-mongodb.service ] && [ -f /lib/systemd/system/mongodb.service ]; then
    ln -s /lib/systemd/system/mongodb.service /etc/systemd/system/unifi-mongodb.service
fi

# --- Inform-Adresse für die Geräte ----------------------------------------
PROPS=/var/lib/unifi/system.properties
if [ -n "${UOS_SYSTEM_IP:-}" ]; then
    log "system_ip=$UOS_SYSTEM_IP"
    if grep -q '^system_ip=' "$PROPS" 2>/dev/null; then
        sed -i "s|^system_ip=.*|system_ip=$UOS_SYSTEM_IP|" "$PROPS"
    else
        echo "system_ip=$UOS_SYSTEM_IP" >> "$PROPS"
    fi
else
    log "WARNUNG: UOS_SYSTEM_IP nicht gesetzt – Geräte kennen dann keine erreichbare Inform-Adresse"
fi

log "Starte systemd"
exec /sbin/init
