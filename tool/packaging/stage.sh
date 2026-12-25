#!/usr/bin/env bash
# Builds the inputs of both Linux images into one tar archive. See README.md.
set -euo pipefail
umask 022

packaging=$(realpath -- "$(dirname -- "$0")")
cd -- "$packaging/../.."
if [[ $# -gt 1 || $(uname -s) != Linux || $(uname -m) != x86_64 ]]; then
  echo 'Usage on Linux x86-64: mise run package:candidate -- [new archive]' >&2
  exit 2
fi
output=$(realpath -m -- "${1:-build/packaging/candidate.tar}")
if [[ -e $output || -L $output ]]; then
  echo "The archive already exists: $output" >&2
  exit 1
fi
mkdir -p -- "$(dirname -- "$output")"
scratch=$(mktemp -d -- "$(dirname -- "$output")/.correlia-packaging.XXXXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
source=$scratch/source
stage=$scratch/stage
mkdir -p -- "$source" "$stage"/{common/config,common/web}

# Build from tracked files only, so ignored and local files cannot be packed.
git ls-files -z | tar --create --null --verbatim-files-from --files-from=- | tar --extract --directory "$source"
cd -- "$source"
flutter pub get --enforce-lockfile

(cd correlia_flutter && flutter build web --no-pub --release --base-href / \
  --no-web-resources-cdn --output "$stage/common/web/app")
# The console reads its API address from this file when it starts.
printf '%s\n' '{"apiUrl":"http://127.0.0.1:18080/"}' > "$stage/common/web/app/assets/assets/config.json"
cp -- correlia_server/config/production.yaml "$stage/common/config/production.yaml"
(cd correlia_server && find migrations schema -type f \
  \( -name '*.sql' -o -name '*.json' -o -name migration_registry.txt \) -exec cp --parents -t "$stage/common" -- {} +)

build_cli() { # <Dart CPU> <entry point>
  (cd correlia_server && dart build cli --target-os linux --target-arch "$1" --target "bin/$2.dart" \
    --output "$scratch/dart/$1/$2")
}
build_go() { # <Go CPU> <module directory> <package> <output>
  CGO_ENABLED=0 GOOS=linux GOARCH=$1 go -C "$2" build -mod=readonly -trimpath -buildvcs=false -o "$4" "$3"
}
for target in amd64:x64 arm64:arm64; do
  arch=${target%:*}
  dart_arch=${target#*:}
  build_cli "$dart_arch" main
  build_cli "$dart_arch" correlia_plugins
  cp -a -- "$scratch/dart/$dart_arch/main/bundle" "$stage/$arch"
  plugins_cli=$scratch/dart/$dart_arch/correlia_plugins/bundle
  cp -- "$plugins_cli/bin/correlia_plugins" "$stage/$arch/bin/correlia-plugins"
  for library in "$plugins_cli"/lib/*; do
    destination=$stage/$arch/lib/${library##*/}
    if [[ -e $destination ]] && ! cmp --silent -- "$library" "$destination"; then
      echo "The two $arch programs need different copies of ${library##*/}" >&2
      exit 1
    fi
    cp -- "$library" "$destination"
  done
  build_go "$arch" tool/evaluation/helper . "$stage/$arch/evaluation"
  build_go "$arch" plugins ./output-nats "$scratch/install/executables/linux_$arch/output-nats"
done
chmod -R u=rwX,go=rX -- "$stage"

# One install call covers both CPUs. The tar export keeps its private modes.
cp -a -- "$stage/amd64" "$scratch/install/amd64"
python3 -I "$packaging/check.py" context "$scratch/install"
docker buildx build --quiet --provenance=false --platform linux/amd64 --file "$packaging/plugins.Dockerfile" \
  --build-arg "VERSION=$(<plugins/output-nats/VERSION)" --output "type=tar,dest=$scratch/plugins.tar" "$scratch/install"
tar --extract --preserve-permissions --file "$scratch/plugins.tar" --directory "$stage"

python3 -I "$packaging/check.py" stage "$stage"
tar --create --file "$scratch/candidate.tar" --numeric-owner --directory "$stage" .
mv -T --no-clobber -- "$scratch/candidate.tar" "$output"
if [[ -e $scratch/candidate.tar ]]; then
  echo "The archive already exists: $output" >&2
  exit 1
fi
printf 'Candidate inputs: %s\n' "$output"
