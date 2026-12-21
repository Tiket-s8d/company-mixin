#!/bin/sh
set -eu

file=${FILE:-}
file=${file#examples/}
name=${file%.jsonnet}
case "$name" in
  ''|*[!a-zA-Z0-9_-]*)
    echo "Usage: make example FILE=oomkilled.jsonnet" >&2
    exit 2 ;;
esac
src="examples/$name.jsonnet"
if [ ! -f "$src" ]; then
  echo "No such example: $src" >&2
  exit 2
fi

out="generated/examples/$name"
mkdir -p "$out"
if [ "$name" = pod ]; then mkdir -p "$out/dashboards"; fi
jsonnet -J vendor -S -m "$out" "$src"
