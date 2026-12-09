#!/usr/bin/env bash
# Hook pre-push (check-adf): bloquea con FAIL, deja pasar sin FAIL, encadena y se desinstala.
# Uso: bash tests/adf-cli/test-prepush.sh
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
export HOME="$W/home"; mkdir -p "$HOME"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL $1"; }
G() { git -c user.email=t@t -c user.name=t "$@"; }

git init -q --bare "$W/remote.git"
P="$W/proj"; mkdir -p "$P"; ( cd "$P" && git init -q -b main . && G commit -q --allow-empty -m a && git remote add origin "$W/remote.git" )
INST="$ROOT/setup/install-prepush.sh"
HOOK="$P/.git/hooks/pre-push"

bash "$INST" "$P" >/dev/null 2>&1; rc=$?
[ $rc -eq 0 ] && [ -x "$HOOK" ] && grep -q 'adf-check:start' "$HOOK" && ok "instala el hook" || bad "instala el hook"
bash "$INST" "$P" >/dev/null 2>&1
[ "$(grep -c 'adf-check:start' "$HOOK")" = 1 ] && ok "idempotente: no duplica el bloque" || bad "idempotente"

out="$( cd "$P" && git push -q origin main 2>&1 )"; rc=$?
[ $rc -eq 0 ] && ok "sin FAIL el push pasa" || bad "sin FAIL el push pasa ($out)"

printf 'adf_vesion: 1\n' > "$P/adf.yaml"
( cd "$P" && G commit -q --allow-empty -m b )
out="$( cd "$P" && git push -q origin main 2>&1 )"; rc=$?
[ $rc -ne 0 ] && echo "$out" | grep -q 'push bloqueado' && echo "$out" | grep -q 'adf_vesion' && ok "con FAIL el push se bloquea y dice por qué" || bad "con FAIL bloquea ($out)"
out="$( cd "$P" && ADF_HOOKS=off git push -q origin main 2>&1 )"; [ $? -eq 0 ] && ok "ADF_HOOKS=off lo desactiva" || bad "ADF_HOOKS=off ($out)"
( cd "$P" && G commit -q --allow-empty -m c )
out="$( cd "$P" && git push -q --no-verify origin main 2>&1 )"; [ $? -eq 0 ] && ok "--no-verify es el bypass del humano" || bad "--no-verify"
rm -f "$P/adf.yaml"

# encadena con un hook propio
bash "$INST" --uninstall "$P" >/dev/null 2>&1; [ ! -e "$HOOK" ] && ok "desinstalar borra un hook que solo era nuestro" || bad "desinstalar"
printf '#!/bin/sh\necho propio-corrio\n' > "$HOOK"; chmod +x "$HOOK"
bash "$INST" "$P" >/dev/null 2>&1
( cd "$P" && G commit -q --allow-empty -m d )
out="$( cd "$P" && git push origin main 2>&1 )"
echo "$out" | grep -q 'propio-corrio' && grep -q 'adf-check:start' "$HOOK" && ok "conserva y encadena un hook propio" || bad "encadena ($out)"
bash "$INST" --uninstall "$P" >/dev/null 2>&1
grep -q 'propio-corrio' "$HOOK" && ! grep -q 'adf-check' "$HOOK" && ok "desinstalar conserva el hook propio" || bad "desinstalar conserva"

# hook de otro intérprete: no se toca
printf '#!/usr/bin/env node\nconsole.log(1)\n' > "$HOOK"
bash "$INST" "$P" >/dev/null 2>&1; rc=$?
[ $rc -ne 0 ] && ! grep -q 'adf-check' "$HOOK" && ok "hook de otro intérprete: no se toca" || bad "otro intérprete"

# link.sh lo instala y --no-prepush lo omite
mkproj() { mkdir -p "$1/tools/dev-toolkit"; ( cd "$ROOT" && tar cf - agents setup skills/*/SKILL.md skills/adf_gate commands templates profiles ) | ( cd "$1/tools/dev-toolkit" && tar xf - ); ( cd "$1" && git init -q . ); }
L="$W/l1"; mkproj "$L"; ( cd "$L" && bash tools/dev-toolkit/setup/link.sh --no-gate >/dev/null 2>&1 )
[ ! -e "$L/.git/hooks/pre-push" ] && ok "link.sh sin --prepush no instala nada (opt-in)" || bad "opt-in"
( cd "$L" && bash tools/dev-toolkit/setup/link.sh --no-gate --prepush >/dev/null 2>&1 )
grep -q 'adf-check:start' "$L/.git/hooks/pre-push" 2>/dev/null && ok "link.sh --prepush lo instala" || bad "link.sh --prepush"
( cd "$L" && bash tools/dev-toolkit/setup/link.sh --no-gate >/dev/null 2>&1 )
grep -q 'adf-check:start' "$L/.git/hooks/pre-push" 2>/dev/null && ok "un link posterior sin flag no lo quita" || bad "persistencia"

echo; echo "$PASS ok, $FAIL fallos"; [ "$FAIL" -eq 0 ]
