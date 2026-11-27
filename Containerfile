# UniFi OS Server als eigenständiges Podman-Image.
#
# Ablauf:
#   1. Offiziellen Ubiquiti-Installer herunterladen
#   2. Das eingebettete OCI-Image (image.tar) aus dem ZIP-Anhang des Installers lesen
#   3. Die Layer zu einem rootfs flachklopfen (inkl. OCI-Whiteouts)
#   4. rootfs + Entrypoint in ein FROM-scratch-Image kopieren
#
# Bauen am besten über ./build.sh (ermittelt automatisch die aktuelle Version).

# ---------------------------------------------------------------------------
# Stage 1 – rootfs aus dem Installer extrahieren
# ---------------------------------------------------------------------------
FROM docker.io/library/ubuntu:22.04 AS extractor

ARG TARGETARCH
# Fallback-URLs (5.1.42). build.sh überschreibt INSTALLER_URL mit der neuesten Version.
ARG INSTALLER_URL=""
ARG INSTALLER_URL_AMD64="https://fw-download.ubnt.com/data/unifi-os-server/5172-linux-x64-5.1.42-12e9e3cf-8f8b-4e54-928c-76b80a10c8a4.42-x64"
ARG INSTALLER_URL_ARM64="https://fw-download.ubnt.com/data/unifi-os-server/f730-linux-arm64-5.1.42-d2bca8bd-d6fc-4d20-99e5-b78235843c2f.42-arm64"

RUN apt-get update \
 && apt-get install -y --no-install-recommends python3 jq curl ca-certificates \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /build

RUN set -e; \
    URL="$INSTALLER_URL"; \
    if [ -z "$URL" ]; then \
      case "$TARGETARCH" in \
        arm64) URL="$INSTALLER_URL_ARM64" ;; \
        amd64) URL="$INSTALLER_URL_AMD64" ;; \
        *) echo "Nicht unterstützte Architektur: $TARGETARCH" >&2; exit 1 ;; \
      esac; \
    fi; \
    echo "Lade Installer: $URL"; \
    curl -fL --retry 5 --retry-delay 2 -o installer.bin "$URL"

# Der Installer ist ein Binary mit angehängtem ZIP (discovery, uosserver, image.tar, ...).
# Python zipfile kommt mit den vorangestellten ELF-Daten zurecht.
RUN python3 -c "import zipfile; zipfile.ZipFile('installer.bin').extract('image.tar', '/build')" \
 && rm -f installer.bin

RUN /bin/bash <<'EXTRACT'
set -euo pipefail

IMAGE_TAR=/build/image.tar
[ -f "$IMAGE_TAR" ] || { echo "image.tar nicht im Installer gefunden" >&2; exit 1; }

mkdir oci
tar xf "$IMAGE_TAR" -C oci/
rm -f "$IMAGE_TAR"

MANIFEST=$(jq -r '.manifests[0].digest' oci/index.json | cut -d: -f2)

mkdir /rootfs
jq -r '.layers[].digest' "oci/blobs/sha256/$MANIFEST" | cut -d: -f2 | \
while read -r layer; do
    echo "Entpacke Layer $layer"
    tar xf "oci/blobs/sha256/$layer" -C /rootfs

    # OCI-Whiteouts anwenden
    find /rootfs -name '.wh.*' 2>/dev/null | while read -r wh; do
        base=$(basename "$wh"); dir=$(dirname "$wh")
        if [ "$base" = ".wh..wh..opq" ]; then
            find "$dir" -mindepth 1 -maxdepth 1 ! -name '.wh..wh..opq' -exec rm -rf {} +
        else
            rm -rf "$dir/${base#.wh.}"
        fi
        rm -f "$wh"
    done
done
rm -rf oci
EXTRACT

# Getty-Units maskieren (im Container sinnlos, erzeugen nur Fehler)
RUN for u in getty.target getty@.service serial-getty@.service console-getty.service container-getty@.service; do \
      ln -sf /dev/null "/rootfs/etc/systemd/system/$u"; \
    done

COPY uos-entrypoint.sh /rootfs/root/uos-entrypoint.sh
RUN chmod 0755 /rootfs/root/uos-entrypoint.sh

# ---------------------------------------------------------------------------
# Stage 2 – finales Image
# ---------------------------------------------------------------------------
FROM scratch

COPY --from=extractor /rootfs /

ARG UOS_VERSION="5.1.42"

LABEL org.opencontainers.image.title="UniFi OS Server" \
      org.opencontainers.image.version="${UOS_VERSION}" \
      org.opencontainers.image.description="UniFi OS Server, aus dem offiziellen Ubiquiti-Installer extrahiert"

ENV container="podman" \
    APP_VERSION="${UOS_VERSION}" \
    APP_MODEL="UOSSERVER" \
    PRODUCT_NAME="UniFi OS Server"

# Persistente Daten
VOLUME ["/persistent", "/data", "/srv", "/var/log", "/var/lib/unifi", "/var/lib/mongodb", "/etc/rabbitmq/ssl"]

EXPOSE 443/tcp 8080/tcp 8443/tcp 8444/tcp 6789/tcp 5005/tcp 9543/tcp 5671/tcp \
       8880/tcp 8881/tcp 8882/tcp 28082/tcp 3478/udp 5514/udp 10003/udp

STOPSIGNAL SIGRTMIN+3

ENTRYPOINT ["/root/uos-entrypoint.sh"]
