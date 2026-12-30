#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
rm -rf node_modules
while read -r name version checksum; do
  curl -fsSL "https://registry.npmjs.org/$name/-/${name##*/}-$version.tgz" -o library.tgz
  [ "sha512-$(openssl dgst -sha512 -binary library.tgz | base64 -w0)" = "$checksum" ] || { echo "$name: wrong checksum"; exit 1; }
  mkdir -p "node_modules/$name"
  tar -xzf library.tgz -C "node_modules/$name" --strip-components=1
done < libraries.txt
rm library.tgz
