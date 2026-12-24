#!/usr/bin/env bash
set -euo pipefail

echo "=== Host Environment Information ==="
echo "User: $(id -un) (UID: $(id -u))"
echo "Hostname: $(hostname)"
echo "Kernel: $(uname -r)"
echo "Date (ISO-8601 UTC): $(date -u +"%Y-%m-%dT%H:%M:%SZ")"

echo ""
echo "=== Disk Usage ==="
df -h

echo ""
echo "=== Memory Usage ==="
if command -v free >/dev/null 2>&1; then
  free -h
else
  echo "free command not available on this host"
fi

echo ""
echo "=== Docker Daemon Status ==="
if command -v docker >/dev/null 2>&1; then
  if docker info >/dev/null 2>&1; then
    docker_ver="$(docker info --format '{{.ServerVersion}}' 2>/dev/null || echo 'unknown')"
    echo "Docker daemon: running (Server version: ${docker_ver})"
  else
    echo "Docker daemon: installed but not running or inaccessible"
  fi
else
  echo "Docker daemon: docker CLI not installed"
fi
