#!/bin/bash
#
# Hermes VM startup script — codifies the app layer we set up by hand.
# Injected via the instance's `startup-script` metadata; GCE runs it as root
# on EVERY boot, so every step is idempotent: safe to run repeatedly, and it
# will NEVER reformat a disk that already holds a filesystem.
#
# View its output later with:
#   sudo journalctl -u google-startup-scripts.service --no-pager
#
set -euo pipefail

# Stable device path from attached_disk device_name = "hermes-data".
# Reliable equivalent of /dev/sdb — GCE does not guarantee sdX ordering,
# but /dev/disk/by-id/google-<device_name> is always the right disk.
DEVICE="/dev/disk/by-id/google-hermes-data"
MOUNT_POINT="/mnt/hermes-data"
CONTAINER_NAME="hermes"
IMAGE="nousresearch/hermes-agent:latest"

echo "[startup] begin"

# --- 1. Format the data disk ONLY if it isn't already ext4 -------------------
# blkid reports the filesystem type; empty/absent => blank disk => safe to
# format. If it already reports ext4, we skip mkfs and preserve the data.
if [ "$(blkid -s TYPE -o value "$DEVICE" 2>/dev/null || true)" != "ext4" ]; then
  echo "[startup] $DEVICE has no ext4 filesystem — formatting (first use only)"
  mkfs.ext4 -m 0 -F "$DEVICE"
else
  echo "[startup] $DEVICE already ext4 — skipping format, data preserved"
fi

# --- 2. Mount it, and persist the mount via fstab using the disk UUID --------
mkdir -p "$MOUNT_POINT"
UUID="$(blkid -s UUID -o value "$DEVICE")"

# Append the fstab entry only if it isn't there yet (idempotent).
# nofail = the VM still boots even if the disk is ever missing.
if ! grep -q "$MOUNT_POINT" /etc/fstab; then
  echo "[startup] writing fstab entry (UUID=$UUID)"
  echo "UUID=$UUID $MOUNT_POINT ext4 discard,defaults,nofail 0 2" >> /etc/fstab
fi

# Mount only if not already mounted.
if ! mountpoint -q "$MOUNT_POINT"; then
  echo "[startup] mounting $MOUNT_POINT"
  mount "$MOUNT_POINT"
fi

# --- 3. Install Docker if absent (wait for egress; force IPv4; retry) --------
if ! command -v docker >/dev/null 2>&1; then
  echo "[startup] installing Docker"
  export DEBIAN_FRONTEND=noninteractive
  # No IPv6 egress on this VM (Cloud NAT is IPv4-only).
  echo 'Acquire::ForceIPv4 "true";' > /etc/apt/apt.conf.d/99force-ipv4
  # Wait for egress to actually be reachable before touching apt — the network
  # path lags VM boot, which is what failed the first run.
  for i in $(seq 1 20); do
    curl -4 -sS -m 5 https://deb.debian.org -o /dev/null 2>/dev/null && break
    echo "[startup] waiting for egress (attempt $i)"; sleep 10
  done
  for i in $(seq 1 10); do
    apt-get update && apt-get install -y docker.io && break
    echo "[startup] apt attempt $i failed; retrying in 15s"; sleep 15
  done
fi
if ! command -v docker >/dev/null 2>&1; then
  echo "[startup] ERROR: Docker still not installed after retries" >&2
  exit 1
fi
systemctl enable --now docker

# --- 4. Ensure the Hermes container is running ------------------------------
# Pull the latest image; tolerate transient network failure by falling back
# to any locally cached image.
docker pull "$IMAGE" || echo "[startup] pull failed — using local image if present"

if docker ps -aq -f "name=^${CONTAINER_NAME}$" | grep -q .; then
  # Container already exists (running or stopped): just make sure it's up.
  # (--restart unless-stopped means Docker usually already started it.)
  echo "[startup] container '$CONTAINER_NAME' exists — ensuring started"
  docker start "$CONTAINER_NAME" || true
else
  # No container yet (fresh VM): create it. Config/keys come from the
  # persistent disk's /opt/data/.env, so no secrets are passed here.
  echo "[startup] creating container '$CONTAINER_NAME'"
  docker run -d \
    --name "$CONTAINER_NAME" \
    --restart unless-stopped \
    --network host \
    -e HERMES_UID=10000 -e HERMES_GID=10000 \
    -v "$MOUNT_POINT:/opt/data" \
    "$IMAGE" gateway run
fi

echo "[startup] complete"
