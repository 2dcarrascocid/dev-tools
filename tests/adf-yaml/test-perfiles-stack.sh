#!/usr/bin/env bash
# Cada perfil de profiles/ es válido en adf.yaml y trae las secciones mínimas.
ROOT=$(cd "$(dirname "$0")/../.." && pwd -P)
TMP=$(mktemp -d 2>/dev/null || mktemp -d -t adf-pf); trap 'rm -rf "$TMP"' EXIT
FAILS=0
# shellcheck source=setup/lib-adf.sh
. "$ROOT/setup/lib-adf.sh"
for f in "$ROOT"/profiles/*.md; do
  n=$(basename "$f" .md)
  printf 'perfiles: [%s]\n' "$n" > "$TMP/adf.yaml"
  if adf_yaml_validate "$TMP/adf.yaml" >/dev/null 2>&1; then echo "ok    perfil $n válido en adf.yaml"
  else echo "FAIL  perfil $n rechazado por adf.yaml"; FAILS=$((FAILS+1)); fi
  if grep -q '^## Capa y alcance' "$f" && grep -q '^## Verificación' "$f"; then echo "ok    perfil $n con secciones mínimas"
  else echo "FAIL  perfil $n sin «Capa y alcance» o «Verificación»"; FAILS=$((FAILS+1)); fi
done
echo "$FAILS fallas"; [ "$FAILS" -eq 0 ]
