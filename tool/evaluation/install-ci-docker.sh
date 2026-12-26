#!/usr/bin/env bash
set -euo pipefail

if [[ ${GITHUB_ACTIONS:-} != true || ${RUNNER_ENVIRONMENT:-} != github-hosted ]]; then
  echo 'Install the evaluation Docker pair only on a disposable GitHub-hosted runner.' >&2
  exit 2
fi
case "${1:-}:${2:-}" in
  29.6.0:5.1.4|29.10.2:5.8.1) ;;
  *) echo 'Expected an exact supported Docker Engine and Compose pair.' >&2; exit 2 ;;
esac

suite=$(. /etc/os-release && echo "$VERSION_CODENAME")
suffix=$(. /etc/os-release && echo "1~ubuntu.$VERSION_ID~$VERSION_CODENAME")
sudo install -d -m 0755 /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/correlia-docker.asc
sudo chmod a+r /etc/apt/keyrings/correlia-docker.asc
printf '%s\n' "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/correlia-docker.asc] https://download.docker.com/linux/ubuntu $suite stable" \
  | sudo tee /etc/apt/sources.list.d/correlia-docker.list >/dev/null
sudo apt-get update
sudo systemctl stop docker.service docker.socket
sudo apt-get install -y --allow-downgrades \
  "docker-ce=5:$1-$suffix" "docker-ce-cli=5:$1-$suffix" \
  "docker-compose-plugin=$2-$suffix" containerd.io
sudo systemctl start docker.service
engine=$(docker version --format '{{.Server.Version}}')
compose=$(docker compose version --short)
compose=${compose#v}
printf 'Engine %s, Compose %s\n' "$engine" "$compose"
[[ $engine == "$1" && $compose == "$2" ]]
