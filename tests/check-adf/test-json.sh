#!/usr/bin/env bash
# check-adf.sh --json: JSON válido, mismo código de salida, detalle por nivel.
# Uso: bash tests/check-adf/test-json.sh
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL $1"; }
js() { node -e 'const j=JSON.parse(require("fs").readFileSync(0,"utf8"));'"$1"; }

P="$W/p"; mkdir -p "$P"
bash "$ROOT/setup/check-adf.sh" --project "$P" --json > "$W/a.json" 2>/dev/null; rc=$?
js 'process.exit(0)' < "$W/a.json" && ok "es JSON válido" || bad "es JSON válido"
bash "$ROOT/setup/check-adf.sh" --project "$P" >/dev/null 2>&1; rc2=$?
[ "$rc" = "$rc2" ] && ok "mismo código de salida que el texto" || bad "código de salida ($rc vs $rc2)"
[ "$(js 'console.log(j.checks.length>=17 && j.resumen.fail===0)' < "$W/a.json")" = true ] && ok "trae todos los checks y el resumen" || bad "checks y resumen"
js 'console.log(j.proyecto)' < "$W/a.json" | grep -q "$(basename "$P")" && ok "incluye el proyecto" || bad "incluye el proyecto"

# adf.yaml con dos errores → FAIL con dos detalles
printf 'adf_vesion: 1\nproveedores: [vim]\n' > "$P/adf.yaml"
bash "$ROOT/setup/check-adf.sh" --project "$P" --json > "$W/b.json" 2>/dev/null; rc=$?
[ "$rc" -eq 1 ] && ok "un FAIL sale con 1" || bad "un FAIL sale con 1 ($rc)"
[ "$(js 'const c=j.checks.find(x=>x.id===17);console.log(c.estado+":"+c.detalle.filter(d=>d.nivel==="fail").length)' < "$W/b.json")" = "FAIL:2" ] && ok "check 17: FAIL con 2 detalles" || bad "check 17 con 2 detalles"
[ "$(js 'console.log(j.resumen.fail)' < "$W/b.json")" = 1 ] && ok "el resumen cuenta el FAIL" || bad "resumen del FAIL"

# comillas y barras en el detalle no rompen el JSON
printf 'adf_version: "x\\y"\n' > "$P/adf.yaml"
bash "$ROOT/setup/check-adf.sh" --project "$P" --json 2>/dev/null | js 'process.exit(0)' && ok "caracteres especiales escapados" || bad "caracteres especiales"

out="$(bash "$ROOT/setup/check-adf.sh" --json --fix 2>&1)"; rc=$?
[ "$rc" -eq 2 ] && ok "--json con --fix es un error de uso" || bad "--json con --fix ($rc)"
echo; echo "$PASS ok, $FAIL fallos"; [ "$FAIL" -eq 0 ]
