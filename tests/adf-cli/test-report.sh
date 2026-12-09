#!/usr/bin/env bash
# adf report / setup/adf-report.sh: conteos desde findings, evidencia, standards y puerta.
# Uso: bash tests/adf-cli/test-report.sh
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
RPT="$ROOT/setup/adf-report.sh"
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL $1"; }
js() { node -e 'const j=JSON.parse(require("fs").readFileSync(0,"utf8"));'"$1"; }

P="$W/p"; mkdir -p "$P"

# ---- proyecto vacío ----
out="$(bash "$RPT" "$P")"
echo "$out" | grep -q 'sin findings registrados' && echo "$out" | grep -q 'sin evidencia registrada' && echo "$out" | grep -q 'sin ejecuciones registradas' && ok "proyecto vacío: lo dice, no inventa" || bad "vacío"
bash "$RPT" --json "$P" | js 'process.exit(0)' && ok "JSON válido en un proyecto vacío" || bad "JSON vacío"

# ---- findings ----
mkdir -p "$P/.adf/findings" "$P/api/.adf/findings"
mkf() { printf -- '---\nid: %s\ntask_id: t\ndescripcion: x\nseveridad: %s\nstatus: %s\n---\n# t\n' "$2" "$3" "$4" > "$1"; }
mkf "$P/.adf/findings/FND-001.md" FND-001 high open
mkf "$P/.adf/findings/FND-002.md" FND-002 low resolved
mkf "$P/api/.adf/findings/FND-003.md" FND-003 critical open     # repo hijo (topología B)
mkf "$P/api/.adf/findings/FND-004.md" FND-004 medium wontfix
printf 'legado\n' > "$P/.adf/findings/F-20251101-101010.md"
j="$(bash "$RPT" --json "$P")"
[ "$(echo "$j" | js 'const f=j.findings;console.log([f.abiertos,f.resueltos,f.wontfix,f.legado].join())')" = "2,1,1,1" ] && ok "cuenta abiertos, resueltos, wontfix y legado (incluye repos hijos)" || bad "conteo de findings ($j)"
[ "$(echo "$j" | js 'const s=j.findings.abiertos_por_severidad;console.log([s.critical,s.high,s.medium,s.low].join())')" = "1,1,0,0" ] && ok "abiertos por severidad" || bad "severidad"

# ---- tareas ----
mkplan() { # id status not_run(0|1) escenarios
  mkdir -p "$P/.claude/evidence/$1"
  { echo "# Plan y cierre — $1"; echo '```yaml'; echo "cierre:"; echo "  status: $2"
    if [ "$3" = 1 ]; then echo "  not_run:"; echo '    - {check: "lint", motivo: "sin eslint"}'; else echo "  not_run: []"; fi
    echo "  scenarios_covered: [$4]"; echo '```'; } > "$P/.claude/evidence/$1/plan.md"
}
mkplan t1 approved 0 '"PAG-01", "PAG-02"'
mkplan t2 needs_review 1 '"PAG-02", "SCP-01"'
mkplan t3 blocked 0 ''
mkplan t4 approved 0 '"PAG-03"'
j="$(bash "$RPT" --json "$P")"
[ "$(echo "$j" | js 'const t=j.tareas;console.log([t.total,t.approved,t.needs_review,t.blocked,t.con_not_run,t.pct_con_not_run].join())')" = "4,2,1,1,1,25" ] && ok "tareas por estado y proporción con not_run" || bad "tareas ($j)"
[ "$(echo "$j" | js 'const e=j.escenarios.find(x=>x.prefijo==="PAG");console.log(e.cubiertos+"/"+e.definidos)')" = "3/$(grep -cE '^- \*\*PAG-[0-9]+\*\*' "$ROOT/standards/paginacion-cursor.md")" ] && ok "escenarios cubiertos (únicos) sobre definidos" || bad "escenarios PAG ($j)"
[ "$(echo "$j" | js 'const e=j.escenarios.find(x=>x.prefijo==="SCP");console.log(e.cubiertos)')" = 1 ] && ok "otro standard cuenta aparte" || bad "SCP"

# ---- certificaciones y puerta ----
mkdir -p "$P/.adf/certifications" "$P/.adf/gate"
: > "$P/.adf/certifications/a.yaml"; : > "$P/.adf/certifications/b.yaml"
printf 'version: 1\ncommit: abc1234\ntimestamp: 2026-12-09T10:00:00-03:00\nresultado: PASS\n' > "$P/.adf/gate/last-run.yaml"
j="$(bash "$RPT" --json "$P")"
[ "$(echo "$j" | js 'console.log(j.certificaciones+":"+j.puerta.resultado+":"+j.puerta.commit)')" = "2:PASS:abc1234" ] && ok "certificaciones y última puerta" || bad "cert/puerta ($j)"

# ---- texto ----
out="$(bash "$RPT" "$P")"
echo "$out" | grep -q 'abiertos 2 · resueltos 1 · wontfix 1' && echo "$out" | grep -q '1 de 4 (25%)' && echo "$out" | grep -q 'Última puerta:    PASS' && ok "el texto muestra los mismos números" || bad "texto ($out)"
out="$(bash "$RPT" --foo "$P" 2>&1)"; [ $? -eq 2 ] && ok "argumento desconocido → 2" || bad "arg desconocido"
out="$(bash "$RPT" "$W/no-existe" 2>&1)"; [ $? -eq 2 ] && ok "proyecto inexistente → 2" || bad "inexistente"

# ---- contra un cierre real de evidence_logger (si cambia su formato, esto avisa) ----
R="$W/real"; mkdir -p "$R"; ( cd "$R" && git init -q . && git -c user.email=t@t -c user.name=t commit -q --allow-empty -m a && echo x > a.js && git add a.js && git -c user.email=t@t -c user.name=t commit -qm b )
cat > "$W/in.json" <<'EOJ'
{"task_id": "20261209-prueba", "status": "needs_review", "layers": ["backend"], "cambios": ["escenarios"],
 "files_touched": ["a.js"], "gate": null, "validators": [], "provisionales": [],
 "not_run": [{"check": "lint", "motivo": "sin eslint"}],
 "scenarios_covered": ["PAG-01", "PAG-02"], "objetivo": "x"}
EOJ
bash "$ROOT/skills/evidence_logger/log.sh" --root "$R" "$W/in.json" >/dev/null 2>&1
j="$(bash "$RPT" --json "$R")"
[ "$(echo "$j" | js 'const t=j.tareas,e=j.escenarios.find(x=>x.prefijo==="PAG");console.log([t.total,t.needs_review,t.con_not_run,e.cubiertos].join())')" = "1,1,1,2" ] && ok "lee un plan.md escrito por log.sh de verdad" || bad "log.sh real ($j)"

echo; echo "$PASS ok, $FAIL fallos"; [ "$FAIL" -eq 0 ]
