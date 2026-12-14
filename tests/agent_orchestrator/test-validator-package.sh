#!/usr/bin/env bash
# validator-package.sh: paquete de entrada del Validator (diff, standards, gate, límites).
# Uso: bash tests/agent_orchestrator/test-validator-package.sh
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
VP="$ROOT/skills/agent_orchestrator/validator-package.sh"
W="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$W"' EXIT
G() { git -c user.email=t@t -c user.name=t "$@"; }
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL $1"; }

P="$W/p"; mkdir -p "$P"; cd "$P" || exit 1
git init -q -b main . && printf 'tmp/\n' > .gitignore && mkdir src && printf 'linea1\nlinea2\n' > src/a.js
G add -A && G commit -qm base
printf 'linea1\nCAMBIADA\n' > src/a.js; printf 'nuevo archivo\n' > src/b.js   # a.js modificado, b.js sin trackear

run() { bash "$VP" --root "$P" "$@" 2>&1; }

out="$(run --task t1 --objetivo "agregar X" --criterio "responde 200" --criterio "sin N+1" --files src/a.js,src/b.js --standards standards/paginacion-cursor.md)"; rc=$?
F="$P/tmp/validator-input-t1.md"
[ $rc -eq 0 ] && [ "$out" = "$F" ] && [ -f "$F" ] && ok "escribe tmp/validator-input-<id>.md e imprime solo la ruta" || bad "ruta ($out)"
grep -q '^agregar X$' "$F" && grep -q -- '- responde 200' "$F" && grep -q -- '- sin N+1' "$F" && ok "objetivo y criterios de aceptación" || bad "objetivo/criterios"
grep -q '^+CAMBIADA' "$F" && grep -q '^-linea2' "$F" && ok "diff de un archivo versionado y modificado" || bad "diff modificado"
grep -q '^+nuevo archivo' "$F" && ok "archivo nuevo sin trackear aparece completo" || bad "archivo nuevo"
grep -q 'no tienes la conversación' "$F" || grep -qi 'No tienes la conversación' "$F" && ok "explica que no hay conversación previa" || bad "aislamiento"
grep -q 'standards/paginacion-cursor.md. — NO EXISTE' "$F" && ok "standard inexistente se declara, no se inventa" || bad "standard inexistente"

# standard real (en el toolkit instalado) con sus escenarios
mkdir -p "$P/tools/dev-toolkit/standards"; cp "$ROOT/standards/paginacion-cursor.md" "$P/tools/dev-toolkit/standards/"
run --task t2 --objetivo x --files src/a.js --standards standards/paginacion-cursor.md >/dev/null
grep -q 'escenarios: PAG-01 PAG-02' "$P/tmp/validator-input-t2.md" && ok "lista los escenarios del standard" || bad "escenarios"

# gate
mkdir -p "$P/.adf/gate"
printf 'version: 1\nmode: quick\ncommit: deadbee\ndirty: true\ndir: "."\nresultado: PASS\nno_verificado:\n  - "lint: sin script"\n' > "$P/.adf/gate/last-run.yaml"
run --task t3 --objetivo x --files src/a.js --gate-dir . >/dev/null; F3="$P/tmp/validator-input-t3.md"
grep -q 'resultado: PASS' "$F3" && grep -q 'no es una corrida --full' "$F3" && grep -q 'commit del gate (deadbee)' "$F3" && grep -q 'lint: sin script' "$F3" && ok "gate: cita resultado y avisa si no es --full o no es el commit actual" || bad "gate"
rm -f "$P/.adf/gate/last-run.yaml"; run --task t4 --objetivo x --files src/a.js --gate-dir . >/dev/null
grep -q 'no hay .adf/gate/last-run.yaml' "$P/tmp/validator-input-t4.md" && ok "sin gate lo dice" || bad "sin gate"

# límite de tamaño
seq 1 400 > src/grande.txt; G add src/grande.txt; G commit -qm g; seq 1 800 | sed 's/^/x/' > src/grande.txt
run --task t5 --objetivo x --files src/grande.txt,src/a.js --max-lines 100 >/dev/null; F5="$P/tmp/validator-input-t5.md"
grep -q 'Diffs omitidos' "$F5" && grep -q 'src/grande.txt. — diff omitido' "$F5" && ok "diff que supera el tope se omite y se nombra" || bad "tope"
grep -q '^+CAMBIADA' "$F5" && ok "lo que sí cabe se incluye" || bad "lo que cabe"

# repo hijo (topología B: raíz sin git)
T="$W/b"; mkdir -p "$T/api"; ( cd "$T/api" && git init -q -b main . && printf 'a\n' > x.js && G add -A && G commit -qm c && printf 'b\n' > x.js )
out="$(bash "$VP" --root "$T" --task tb --objetivo x --files api/x.js 2>&1)"
grep -q 'Repo: .api.' "$T/tmp/validator-input-tb.md" && grep -q '^+b' "$T/tmp/validator-input-tb.md" && ok "repo hijo: diff dentro de su repo" || bad "repo hijo ($out)"

# validación de argumentos
out="$(run --task 'a/b' --objetivo x --files src/a.js)"; [ $? -eq 2 ] && ok "task id con barra → rechazado" || bad "task id"
out="$(run --task t --objetivo x --files ../etc/passwd)"; [ $? -eq 2 ] && ok "ruta con .. → rechazada" || bad "ruta con .."
out="$(run --task t --objetivo x --files /etc/passwd)"; [ $? -eq 2 ] && ok "ruta absoluta → rechazada" || bad "ruta absoluta"
out="$(run --task t --files src/a.js)"; [ $? -eq 2 ] && ok "sin objetivo → error de uso" || bad "sin objetivo"
out="$(run --task t --objetivo x)"; [ $? -eq 2 ] && ok "sin --files → error de uso" || bad "sin files"
perl -e 'alarm 10; exec @ARGV' bash "$VP" --task >/dev/null 2>&1; rc=$?
[ $rc -eq 2 ] && ok "opción sin valor → error de uso" || bad "opción sin valor (rc=$rc)"
rm "$P/.gitignore"
run --task t6 --objetivo x --files src/a.js >/dev/null
grep -q 'AVISO: .tmp/. no está en .gitignore' "$P/tmp/validator-input-t6.md" && ok "avisa si tmp/ no está ignorado" || bad "aviso gitignore"

echo; echo "$PASS ok, $FAIL fallos"; [ "$FAIL" -eq 0 ]
