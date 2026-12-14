#!/usr/bin/env bash
# La regla de secretos llega a todos los roles y a todos los CLIs, y check-adf
# detecta y repara una copia alterada o ausente (sobre una copia del toolkit).
ROOT=$(cd "$(dirname "$0")/../.." && pwd -P)
TMP=$(mktemp -d 2>/dev/null || mktemp -d -t adf-secretos)
trap 'rm -rf "$TMP"' EXIT
FAILS=0
check() { d=$1; shift; if "$@" >/dev/null 2>&1; then echo "ok    $d"; else echo "FAIL  $d"; FAILS=$((FAILS + 1)); fi; }
H='## Secretos y contexto (obligatorio)'

(cd "$ROOT" && tar cf - agents setup skills commands standards templates README.md VERSION) | (cd "$TMP" && tar xf -)
roles=$(ls "$ROOT"/agents/shared/*.md | wc -l | tr -d ' ')
for p in claude gemini opencode codex copilot; do
  check "$p: la regla está en los $roles roles" test "$(grep -rlF "$H" "$TMP/agents/dist/$p" | wc -l | tr -d ' ')" = "$roles"
done
check "dist/ sin marcadores adf:secretos" sh -c "! grep -rq 'adf:secretos' '$TMP/agents/dist'"

f="$TMP/agents/shared/backend-dev.md"
sed 's/Nunca leas ni muestres/Puedes leer/' "$f" > "$f.n" && mv "$f.n" "$f"
check "check-adf detecta el bloque alterado" sh -c "bash '$TMP/setup/check-adf.sh' 2>&1 | grep -q 'bloque de secretos difiere'"
bash "$TMP/setup/check-adf.sh" --fix >/dev/null 2>&1
check "--fix lo restaura" grep -q 'Nunca leas ni muestres' "$f"

awk '/adf:secretos:start/{s=1} !s{print} /adf:secretos:end/{s=0}' "$f" > "$f.n" && mv "$f.n" "$f"
check "check-adf detecta el bloque ausente" sh -c "bash '$TMP/setup/check-adf.sh' 2>&1 | grep -q 'falta el bloque de secretos'"
bash "$TMP/setup/check-adf.sh" --fix >/dev/null 2>&1
check "--fix lo inserta de nuevo" grep -qF "$H" "$f"

[ "$FAILS" -eq 0 ]
