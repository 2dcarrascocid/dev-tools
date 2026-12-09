#!/usr/bin/env bash
# adf new-standard: nombre, prefijo, destino, no pisar y compatibilidad con el check 7.
# Uso: bash tests/adf-cli/test-new-standard.sh
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
export HOME="$W/home" ADF_HOME="$W/st"; mkdir -p "$HOME"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL $1"; }

P="$W/proj"; mkdir -p "$P/tools/dev-toolkit"
( cd "$ROOT" && tar cf - agents setup skills bin commands templates profiles standards VERSION ) | ( cd "$P/tools/dev-toolkit" && tar xf - )
( cd "$P" && git init -q . )
ADF="$P/tools/dev-toolkit/bin/adf"
run() { ( cd "$P" && bash "$ADF" new-standard "$@" 2>&1 ); }

out="$(run manejo-de-errores --prefijo ERR)"; rc=$?
[ $rc -eq 0 ] && [ -f "$P/standards/manejo-de-errores.md" ] && ok "crea el standard local" || bad "crea el standard local ($out)"
f="$P/standards/manejo-de-errores.md"
grep -q '^- Prefijo: ERR$' "$f" && grep -q '^- \*\*ERR-01\*\*' "$f" && ok "prefijo en la lista y en el escenario" || bad "prefijo"
grep -q '^Manejo de errores$' "$f" && ok "título legible" || bad "título"
grep -q "^- Creado: $(date +%Y-%m-%d)" "$f" && grep -q '^- Estado: APROBADO' "$f" && ok "fecha y estado" || bad "fecha y estado"
! grep -q 'Plantilla de standards' "$f" && ok "sin el encabezado de la plantilla" || bad "encabezado"
[ ! -e "$P/tools/dev-toolkit/standards/manejo-de-errores.md" ] && ok "no toca los standards del toolkit instalado" || bad "toolkit intacto"

out="$(run manejo-de-errores)"; rc=$?
[ $rc -eq 1 ] && echo "$out" | grep -q 'no se pisa' && ok "no pisa uno existente" || bad "no pisa ($out)"
out="$(run Mal_Nombre)"; [ $? -eq 2 ] && ok "rechaza un nombre que no es kebab-case" || bad "nombre inválido ($out)"
out="$(run otro --prefijo ab)"; [ $? -eq 2 ] && ok "rechaza un prefijo inválido" || bad "prefijo inválido ($out)"
out="$(run paginacion-x)"; grep -q '^- Prefijo: PAG$' "$P/standards/paginacion-x.md" && ok "prefijo por defecto = 3 primeras letras" || bad "prefijo por defecto"

( cd "$P" && bash "$ADF" check --json 2>/dev/null ) > "$W/c.json"
[ "$(node -e 'const j=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"));const c=j.checks.find(x=>x.id===7);console.log(c.estado)' "$W/c.json")" != FAIL ] && ok "el check 7 no marca FAIL" || bad "check 7"

# dentro del propio toolkit: genérico
T="$W/tk"; mkdir -p "$T"; ( cd "$ROOT" && tar cf - agents setup skills bin commands templates profiles standards VERSION ) | ( cd "$T" && tar xf - )
out="$( cd "$T" && bash bin/adf new-standard validacion-entradas --prefijo VAL 2>&1 )"
[ -f "$T/standards/validacion-entradas.md" ] && ok "en el repo del toolkit crea un standard genérico" || bad "genérico ($out)"
( cd "$T" && bash setup/check-adf.sh 2>&1 ) | grep -qE '^  OK +7\.' && ok "el genérico nuevo pasa el check 7" || bad "el genérico nuevo pasa el check 7"

echo; echo "$PASS ok, $FAIL fallos"; [ "$FAIL" -eq 0 ]
