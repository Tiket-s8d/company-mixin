#!/bin/sh
set -eu
# Render first so a Jsonnet error leaves the previous output untouched.
stage=$(mktemp -d .render.XXXXXXXX)
cleanup() {
  rm -f "$stage"/dashboards/*.json "$stage"/*.yaml
  rmdir "$stage/dashboards" "$stage"
}
trap cleanup EXIT
mkdir -p "$stage/dashboards"
jsonnet -J vendor -S -m "$stage" main.jsonnet >/dev/null
mkdir -p generated/dashboards
# Only generated files belong in this directory.
rm -f generated/dashboards/*.json
cp "$stage"/*.yaml generated/
for board in "$stage"/dashboards/*.json; do
  if [ -f "$board" ]; then cp "$board" generated/dashboards/; fi
done
echo "Generated rules and dashboards in generated/"
