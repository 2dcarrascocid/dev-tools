#!/usr/bin/env bash
# Corre todas las pruebas del toolkit (tests/*/test-*.sh) y resume.
# Uso: bash tests/run-all.sh [filtro]     (filtro = texto que debe aparecer en la ruta)
# Las de app_documentation necesitan Node y sus dependencias: si faltan, se omiten.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1
. setup/node.sh
adf_node_require 18 "las pruebas" || exit 1
LOGF="$(mktemp)"
PASS=0; FAILN=0; SKIPN=0; FAILED=""
for t in tests/*/test-*.sh; do
  [ -n "${1:-}" ] && case "$t" in *"$1"*) ;; *) continue ;; esac
  case "$t" in
    tests/app_documentation/*)
      if ! command -v node >/dev/null 2>&1 || [ ! -d skills/app_documentation/tools/node_modules ]; then
        printf '  SKIP  %s (falta node o npm ci en skills/app_documentation/tools)\n' "$t"; SKIPN=$((SKIPN+1)); continue
      fi ;;
  esac
  if bash "$t" >"$LOGF" 2>&1; then printf '  ok    %s\n' "$t"; PASS=$((PASS+1))
  else printf '  FAIL  %s\n' "$t"; tail -5 "$LOGF" | sed 's/^/        /'; FAILN=$((FAILN+1)); FAILED="$FAILED $t"; fi
done
rm -f "$LOGF"
echo; echo "$PASS ok, $FAILN fallos, $SKIPN omitidas"
[ "$FAILN" -eq 0 ]
