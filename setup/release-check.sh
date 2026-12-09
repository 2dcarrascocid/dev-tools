#!/usr/bin/env bash
# Verifica las precondiciones de un release y, si todo pasa, imprime los comandos del tag.
# Solo lee: nunca crea tags ni hace push.
# Uso: bash setup/release-check.sh X.Y.Z [--offline]
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
V="${1:-}"; OFFLINE=0; [ "${2:-}" = "--offline" ] && OFFLINE=1
printf '%s' "$V" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || { echo "uso: release-check.sh X.Y.Z [--offline]" >&2; exit 2; }
cd "$ROOT" || exit 2
FAIL=0
ok()  { echo "  OK    $1"; }
bad() { echo "  FALLA $1"; FAIL=$((FAIL + 1)); }

br="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"
[ "$br" = main ] && ok "estás en main" || bad "estás en '$br', no en main"
[ -z "$(git status --porcelain)" ] && ok "árbol limpio" || bad "hay cambios sin commitear"
if [ "$OFFLINE" -eq 0 ]; then
  if git fetch -q origin 2>/dev/null; then
    [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main 2>/dev/null)" ] && ok "al día con origin/main" || bad "main local difiere de origin/main"
    git ls-remote --tags origin "refs/tags/v$V" 2>/dev/null | grep -q . && bad "el tag v$V ya existe en el remoto" || ok "el tag v$V no existe en el remoto"
  else
    bad "no se pudo consultar origin (usa --offline para omitirlo)"
  fi
fi
git rev-parse -q --verify "refs/tags/v$V" >/dev/null && bad "el tag v$V ya existe localmente" || ok "el tag v$V no existe localmente"
[ "$(tr -d '[:space:]' < VERSION 2>/dev/null)" = "$V" ] && ok "VERSION = $V" || bad "VERSION no es $V"
grep -Eq "^## \[$V\] - [0-9]{4}-[0-9]{2}-[0-9]{2}" CHANGELOG.md && ok "CHANGELOG tiene la sección [$V]" || bad "CHANGELOG sin sección '## [$V] - AAAA-MM-DD'"
pend="$(awk '/^## \[Sin publicar\]/{f=1;next} /^## \[/{f=0} f && NF' CHANGELOG.md | head -1)"
[ -z "$pend" ] && ok "«Sin publicar» está vacía" || bad "«Sin publicar» aún tiene contenido"
bash agents/build.sh >/dev/null 2>&1
[ -z "$(git status --porcelain agents/dist)" ] && ok "agents/dist al día" || bad "agents/dist no coincide con build.sh"
bash setup/check-adf.sh >"${TMPDIR:-/tmp}/rc.$$" 2>&1; rc=$?
[ "$rc" -eq 0 ] && ok "check-adf sin FAIL" || bad "check-adf con FAIL"; rm -f "${TMPDIR:-/tmp}/rc.$$"

echo
if [ "$FAIL" -eq 0 ]; then
  echo "Todo listo. Publica tú:"
  echo "  git tag v$V && git push origin v$V"
else
  echo "$FAIL comprobación(es) fallaron: no publiques todavía."; exit 1
fi
