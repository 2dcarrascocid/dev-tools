#!/usr/bin/env bash
# Comando adf: ayuda, detección de proyecto, init, link, check, version, delegación.
# Uso: bash tests/adf-cli/test-adf.sh
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
export ADF_HOME="$W/state" HOME="$W/home"; mkdir -p "$HOME"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL $1"; }

mkproj() {  # $1 = carpeta
  mkdir -p "$1/tools/dev-toolkit"
  ( cd "$ROOT" && tar cf - agents setup skills bin commands templates profiles VERSION ) | ( cd "$1/tools/dev-toolkit" && tar xf - )
  ( cd "$1" && git init -q . )
}
P="$W/proj"; mkproj "$P"; ADF="$P/tools/dev-toolkit/bin/adf"

out="$(bash "$ADF" help)"; echo "$out" | grep -q 'adf init' && ok "help lista los comandos" || bad "help"
out="$(bash "$ADF" version)"; echo "$out" | grep -q "^dev-toolkit $(tr -d '[:space:]' < "$ROOT/VERSION")" && ok "version" || bad "version ($out)"
out="$(bash "$ADF" nada 2>&1)"; rc=$?; [ $rc -eq 2 ] && echo "$out" | grep -q desconocido && ok "comando desconocido → 2" || bad "comando desconocido"

out="$(cd "$W" && bash "$ADF" check 2>&1)"; rc=$?
[ $rc -ne 0 ] && echo "$out" | grep -q 'no encuentro un proyecto' && ok "fuera de un proyecto avisa" || bad "fuera de un proyecto ($out)"

( cd "$P" && bash "$ADF" init --proveedores claude,codex >/dev/null 2>&1 ); rc=$?
[ $rc -eq 0 ] && grep -q '^proveedores: \[claude, codex\]' "$P/adf.yaml" && ok "init crea adf.yaml con los proveedores" || bad "init crea adf.yaml"
[ -d "$P/.claude" ] && [ -d "$P/.codex" ] && [ ! -e "$P/.gemini" ] && ok "init corre link con el filtro" || bad "init corre link con el filtro"
before="$(cat "$P/adf.yaml")"; ( cd "$P" && bash "$ADF" init --proveedores gemini >/dev/null 2>&1 )
[ "$(cat "$P/adf.yaml")" = "$before" ] && ok "init no pisa un adf.yaml existente" || bad "init no pisa adf.yaml"
( cd "$P" && bash "$ADF" init --proveedores vim >/dev/null 2>&1 ); [ "$(cat "$P/adf.yaml")" = "$before" ] && ok "init con adf.yaml existente ignora argumentos inválidos" || bad "init existente"

P2="$W/proj2"; mkproj "$P2"
out="$(cd "$P2" && bash "$P2/tools/dev-toolkit/bin/adf" init --proveedores vim 2>&1)"; rc=$?
[ $rc -ne 0 ] && [ ! -e "$P2/adf.yaml" ] && ok "init con proveedor inválido no deja archivo" || bad "init inválido ($out)"
( cd "$P2" && bash "$P2/tools/dev-toolkit/bin/adf" init >/dev/null 2>&1 )
! grep -q '^proveedores:' "$P2/adf.yaml" && [ -d "$P2/.gemini" ] && [ -d "$P2/.opencode" ] && ok "init sin --proveedores enlaza los cinco" || bad "init sin --proveedores"

out="$(cd "$P/src" 2>/dev/null || cd "$P"; mkdir -p "$P/src/a"; cd "$P/src/a" && bash "$ADF" check 2>&1)"
echo "$out" | grep -q '17\. adf.yaml' && ok "check funciona desde una subcarpeta" || bad "check desde subcarpeta"
out="$(cd "$P" && bash "$ADF" doctor 2>&1)"; echo "$out" | grep -q 'Herramientas globales' && ok "doctor corre check y herramientas" || bad "doctor"

out="$(cd "$P" && bash "$ADF" profiles 2>&1)"
echo "$out" | grep -q -- '- flutter' && echo "$out" | grep -q 'no declara perfiles' && ok "profiles lista los disponibles y lo declarado" || bad "profiles ($out)"
printf 'perfiles: [flutter]\n' >> "$P/adf.yaml"
out="$(cd "$P" && bash "$ADF" profiles 2>&1)"; echo "$out" | grep -q 'Declarados en adf.yaml' && ok "profiles muestra los declarados" || bad "profiles declarados ($out)"

# delegación: un adf "global" cede al del proyecto
G="$W/global"; mkproj "$G"; echo "9.9.9" > "$G/tools/dev-toolkit/VERSION"
out="$(cd "$P" && bash "$G/tools/dev-toolkit/bin/adf" version)"
echo "$out" | grep -q "dev-toolkit $(tr -d '[:space:]' < "$ROOT/VERSION")" && ok "el adf global cede al del proyecto" || bad "delegación ($out)"

# opción sin valor: error de uso, no un bucle (alarm corta si se cuelga)
for a in "init --proveedores" "new-standard algo --prefijo"; do
  # shellcheck disable=SC2086
  ( cd "$P" && perl -e 'alarm 10; exec @ARGV' bash "$ADF" $a >/dev/null 2>&1 ); rc=$?
  [ $rc -eq 2 ] && ok "$a sin valor → error de uso" || bad "$a sin valor (rc=$rc)"
done

# install-path
out="$(bash "$ADF" install-path 2>&1)"; [ -L "$HOME/.local/bin/adf" ] && ok "install-path crea el enlace" || bad "install-path ($out)"
out="$(cd "$P" && "$HOME/.local/bin/adf" version)"; echo "$out" | grep -q '^dev-toolkit' && ok "el enlace funciona" || bad "el enlace funciona ($out)"

echo; echo "$PASS ok, $FAIL fallos"; [ "$FAIL" -eq 0 ]
