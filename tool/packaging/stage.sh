#!/usr/bin/env bash
# Builds the two server programs for this CPU into one folder. The Dockerfile runs it.
set -euo pipefail

out=$1
scratch=$(mktemp -d)
for program in main correlia_plugins; do
  (cd correlia_server && dart build cli --target "bin/$program.dart" --output "$scratch/$program")
done
cp -a -- "$scratch/main/bundle" "$out"
cp -- "$scratch/correlia_plugins/bundle/bin/correlia_plugins" "$out/bin/correlia-plugins"
for library in "$scratch"/correlia_plugins/bundle/lib/*; do
  shared=$out/lib/${library##*/}
  if [[ -e $shared ]] && ! cmp --silent -- "$library" "$shared"; then
    echo "The two programs need different copies of ${library##*/}" >&2
    exit 1
  fi
  cp -- "$library" "$shared"
done
