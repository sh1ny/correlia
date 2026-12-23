#!/usr/bin/env bash
# Switches a throwaway CI machine's Docker to the containerd image store, which can
# save and load OCI archives. Do not run this on your own machine: it restarts Docker.
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true ]] || { echo 'This script is only for GitHub runners' >&2; exit 2; }
settings=/etc/docker/daemon.json
current=$(sudo cat "$settings" 2>/dev/null || echo '{}')
jq '.features["containerd-snapshotter"] = true' <<<"$current" | sudo tee "$settings" >/dev/null
sudo systemctl restart docker
docker info --format '{{.DriverStatus}}' | grep -q containerd
