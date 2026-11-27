#!/usr/bin/env bash
# Builds the UniFi OS Server image with Docker (default) or Podman.
#
#   ./build.sh                    # Docker, latest release, host architecture
#   ENGINE=podman ./build.sh      # build with Podman instead
#   ARCH=amd64 ./build.sh         # build for x86_64
#   UOS_VERSION=5.1.42 INSTALLER_URL=https://... ./build.sh   # pinned version
set -euo pipefail
cd "$(dirname "$0")"

ENGINE="${ENGINE:-docker}"
IMAGE="${IMAGE:-localhost/unifi-os-server}"

case "$ENGINE" in
    docker|podman) ;;
    *) echo "Unsupported ENGINE=$ENGINE (use docker or podman)" >&2; exit 1 ;;
esac
command -v "$ENGINE" >/dev/null || { echo "$ENGINE is not installed" >&2; exit 1; }
"$ENGINE" info >/dev/null 2>&1 || { echo "$ENGINE is not running (Docker Desktop started? podman machine start?)" >&2; exit 1; }

if [ -z "${ARCH:-}" ]; then
    case "$ENGINE" in
        docker) HOST_ARCH=$(docker info --format '{{.Architecture}}') ;;
        podman) HOST_ARCH=$(podman info --format '{{.Host.Arch}}') ;;
    esac
    case "$HOST_ARCH" in
        arm64|aarch64) ARCH=arm64 ;;
        amd64|x86_64)  ARCH=amd64 ;;
        *) echo "Unknown architecture '$HOST_ARCH', please set ARCH=amd64|arm64" >&2; exit 1 ;;
    esac
fi
case "$ARCH" in
    arm64) PLATFORM=linux-arm64 ;;
    amd64) PLATFORM=linux-x64 ;;
    *) echo "Unsupported ARCH=$ARCH (use amd64 or arm64)" >&2; exit 1 ;;
esac

if [ -z "${INSTALLER_URL:-}" ]; then
    echo "Looking up latest UniFi OS Server version for $PLATFORM ..."
    API="https://fw-update.ubnt.com/api/firmware-latest?filter=eq~~product~~unifi-os-server&filter=eq~~platform~~${PLATFORM}&filter=eq~~channel~~release"
    if JSON=$(curl -fsS -m 30 "$API") && command -v jq >/dev/null; then
        UOS_VERSION=$(jq -r '._embedded.firmware[0].version // empty' <<<"$JSON" | sed 's/^v//')
        INSTALLER_URL=$(jq -r '._embedded.firmware[0]._links.data.href // empty' <<<"$JSON")
    fi
    if [ -z "${INSTALLER_URL:-}" ]; then
        echo "Could not determine version (jq installed? network?) – using fallback from Containerfile (5.1.42)." >&2
        UOS_VERSION=5.1.42
    fi
fi
UOS_VERSION="${UOS_VERSION:-unknown}"

echo "Building $IMAGE:$UOS_VERSION for linux/$ARCH with $ENGINE"
# The Containerfile uses heredocs, which require BuildKit on Docker.
[ "$ENGINE" = docker ] && export DOCKER_BUILDKIT=1
"$ENGINE" build \
    --platform "linux/$ARCH" \
    --build-arg "UOS_VERSION=$UOS_VERSION" \
    ${INSTALLER_URL:+--build-arg "INSTALLER_URL=$INSTALLER_URL"} \
    -t "$IMAGE:$UOS_VERSION" \
    -t "$IMAGE:latest" \
    -f Containerfile .

echo
echo "Done: $IMAGE:$UOS_VERSION ($ENGINE)"
if [ "$ENGINE" = docker ]; then
    echo "Start with: UOS_SYSTEM_IP=<your-host-ip> ./run.sh"
else
    echo "Start with: ENGINE=podman UOS_SYSTEM_IP=<your-host-ip> ./run.sh"
fi
