#!/usr/bin/env bash
set -euo pipefail

if [[ ${GITHUB_ACTIONS:-} != true || ${RUNNER_ENVIRONMENT:-} != github-hosted ]]; then
  echo 'Run contract mutations only on a disposable GitHub-hosted runner.' >&2
  exit 2
fi
root=$(git rev-parse --show-toplevel)
base=${CORRELIA_EVAL_TEST_BUNDLE:?missing checked bundle}
scratch=$(mktemp -d "${RUNNER_TEMP:-/tmp}/correlia-m3c6-sweep.XXXXXXXX")
variants=()
cleanup() {
  for tag in "${variants[@]}"; do docker image rm "$tag" >/dev/null; done
  rm -rf -- "$scratch"
}
trap cleanup EXIT
image=$(<"$base/image-reference")

red() {
  local name=$1 file=$2 selector=$3 pattern=$4 bundle=$5 status=0
  local source=${6:-$root}
  (cd "$source/tool" && CORRELIA_EVAL_TEST_BUNDLE="$bundle" mise exec -- dart test \
    "$file" --name "$selector" --reporter expanded) > "$scratch/$name.log" 2>&1 || status=$?
  if (( status != 1 )) || ! grep -Eq "$pattern" "$scratch/$name.log"; then
    cat "$scratch/$name.log" >&2
    echo "mutation $name did not fail its specified assertion" >&2
    exit 1
  fi
  echo "mutation rejected: $name"
}

copy_bundle() {
  local destination=$scratch/$1
  mkdir -- "$destination"
  for path in "$base/"*; do
    if [[ ${path##*/} != correlia-image.tar && $path != *.md ]]; then cp -a -- "$path" "$destination/"; fi
  done
}

helper_variant() {
  local name=$1 file=$2 edit=$3
  copy_bundle "$name"
  local directory=$scratch/$name variant="${image}-${name}"
  mkdir -- "$directory/build"
  cp -a -- "$root/tool/evaluation/helper" "$directory/src"
  sed -i -- "$edit" "$directory/src/$file"
  CGO_ENABLED=0 go -C "$directory/src" build -mod=readonly -trimpath -o "$directory/build/evaluation" .
  printf '%s\n' 'ARG base' 'FROM ${base}' 'COPY evaluation /opt/correlia/evaluation' > "$directory/build/Dockerfile"
  docker build --build-arg "base=$image" --tag "$variant" "$directory/build" >&2
  variants+=("$variant")
  sed -i -- "s|$image|$variant|g" "$directory/compose.yaml"
  printf '%s\n' "$variant" > "$directory/image-reference"
}

# A sender that posts nothing cannot pass the real Alertmanager exercise.
copy_bundle replay-source
sed -i -- 's/| curl .*/| cat >\/dev\/null/' "$scratch/replay-source/send-example"
red replay-source evaluation/test/receive_test.dart '^real_alertmanager_delivers_' \
  'Expected: contains.*CorreliaEvaluation' "$scratch/replay-source"

# Give the shared namespace an address and remove its outbound isolation.
copy_bundle outbound-route
sed -i -- '/^  postgres:/,/^  nats:/ s/network_mode: none/network_mode: bridge/' "$scratch/outbound-route/compose.yaml"
red outbound-route evaluation/test/network_test.dart '^separate_peer_cannot_dial_any_listener$' \
  'NetworkMode.*none|AssertionError' "$scratch/outbound-route"

# Free the second host interface without changing the app's local policy.
helper_variant wildcard-bind relay.go 's/mapping{"tcp4", route.address,/mapping{"tcp4", "0.0.0.0" + route.address[9:],/'
red wildcard-bind evaluation/test/network_test.dart '^separate_peer_cannot_dial_any_listener$' \
  'Unexpected TCP connection' "$scratch/wildcard-bind"

helper_variant private-file-mode credentials.go 's/info.Mode().Perm() != mode || //'
red private-file-mode evaluation/test/credentials_test.dart '^missing_invalid_sample_or_mismatched_files_stop_before_init$' \
  'Expected: not <0>' "$scratch/private-file-mode"

copy_bundle restart-policy
sed -i -- '/^  correlia:$/a\    restart: unless-stopped' "$scratch/restart-policy/compose.yaml"
red restart-policy evaluation/test/lifecycle_test.dart '^no_automatic_start_after_crash_or_daemon_restart$' \
  'unless-stopped' "$scratch/restart-policy"

copy_bundle pinned-work
sed -i -- 's/if :blocked_input$/if false/' "$scratch/pinned-work/upgrade-check.sql"
red pinned-work evaluation/test/upgrade_test.dart '^unfinished_old_pin_or_incorrect_candidate_blocks_migration$' \
  'Expected: not <0>' "$scratch/pinned-work"

# Change the installed Compose project name, not the temporary CI namespace.
copy_bundle install-identity
sed -i -- 's/^name: correlia-eval$/name: correlia-unrelated/' "$scratch/install-identity/compose.yaml"
red install-identity evaluation/test/lifecycle_test.dart '^fixed_project_selects_the_same_volumes_outside_the_checkout$' \
  'Expected: .correlia-eval' "$scratch/install-identity"

copy_bundle migration-order
sed -i -- '/^PGPASSFILE=/,/^  -f \/install\/upgrade-check.sql$/d' "$scratch/migration-order/start-correlia"
red migration-order evaluation/test/lifecycle_test.dart '^migration_refusal_leaves_the_active_snapshot_' \
  'Expected: not <0>' "$scratch/migration-order"

source_copy=$scratch/checkout
git clone --quiet --shared --no-tags "$root" "$source_copy"
export MISE_TRUSTED_CONFIG_PATHS="$root:$source_copy"
(cd "$source_copy" && mise exec -- flutter pub get --enforce-lockfile)
cp "$root/tool/evaluation/bundle/compose.yaml" "$scratch/compose-original"
sed -i -- 's/pull_policy: never/pull_policy: missing/' "$source_copy/tool/evaluation/bundle/compose.yaml"
red missing-image-registry evaluation/test/bundle_test.dart '^missing_local_image_cannot_pull_or_build$' \
  'No such image|Expected: <0>' "$base" "$source_copy"
cp "$scratch/compose-original" "$source_copy/tool/evaluation/bundle/compose.yaml"

sed -i -- "s/engine: '29.10.2'/engine: '29.6.0'/" "$source_copy/.github/workflows/ci.yml"
red docker-pair test/ci_workflow_test.dart '^evaluation checks run on both supported pairs' \
  '29.10.2' "$base" "$source_copy"

cp "$root/tool/evaluation/build.sh" "$scratch/build-original"
sed -i -- "/^cp -- tool\\/evaluation\\/Dockerfile/a\\cp correlia_server/config/passwords.yaml \\\"\\\$context/private-canary\\\"" \
  "$source_copy/tool/evaluation/build.sh"
red staged-context evaluation/test/bundle_test.dart '^canaries_absent_from_context_image_history_args_and_logs$' \
  'private build input leaked to staged context' "$base" "$source_copy"
cp "$scratch/build-original" "$source_copy/tool/evaluation/build.sh"

sed -i -- "/'correlia_server\\/migrations\\/\\*.json'/d" "$source_copy/tool/evaluation/build.sh"
red package-contents evaluation/test/bundle_test.dart '^canaries_absent_from_context_image_history_args_and_logs$' \
  'AssertionError: opt/correlia/migrations/' "$base" "$source_copy"

CORRELIA_EVAL_MUTATE_EXPIRY_ACK=1 red expiry-acknowledgement \
  evaluation/test/upgrade_test.dart '^normal_dead_letter_expiry_unblocks_upgrade_without_acknowledgement$' \
  "Expected: '2'" "$base"