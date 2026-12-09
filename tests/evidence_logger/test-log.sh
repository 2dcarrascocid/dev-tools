#!/usr/bin/env bash
# Autotest de skills/evidence_logger/log.sh con repos temporales (nada se
# escribe en el toolkit ni en ningún proyecto).
#
# Uso: bash tests/evidence_logger/test-log.sh [-q]   (sale 1 si algún caso falla)
# Compatible con bash 3.2, Git Bash y Linux.

ROOT=$(cd "$(dirname "$0")/../.." && pwd -P)
LOG="$ROOT/skills/evidence_logger/log.sh"
GATE="$ROOT/skills/adf_gate/adf_gate.sh"
QUIET=0; [ "${1:-}" = "-q" ] && QUIET=1
WORK=$(mktemp -d 2>/dev/null || mktemp -d -t adf-log-test)
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAILS=0

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

say() { [ "$QUIET" -eq 1 ] || echo "$1"; }
ok() { PASS=$((PASS + 1)); say "  ok   $1"; }
bad() { FAILS=$((FAILS + 1)); echo "FALLA: $1"; }
has() { grep -qF -- "$2" "$1" 2>/dev/null; }
check() { # descripción comando...
  local d="$1"; shift
  if "$@"; then ok "$d"; else bad "$d"; printf '%s\n' "$OUT" | sed 's/^/      /' | head -12; fi
}

initrepo() { # dir
  mkdir -p "$1/src"
  (cd "$1" && git init -q && git config user.email t@t && git config user.name t &&
    git config core.autocrlf false && printf '.adf/gate/\n.claude/evidence/\n' > .gitignore &&
    echo base > base.txt && git add -A && git commit -qm base)
}
newrepo() { P="$WORK/$1"; rm -rf "$P"; initrepo "$P"; echo "const x = 1;" > "$P/src/a.js"; }

# fakegate <repo> <resultado> <estado_tests> [estado_lint] [dir]
fakegate() {
  local r="$1" d="${5:-.}"
  mkdir -p "$r/.adf/gate"
  {
    echo "version: 1"
    echo "mode: full"
    echo "commit: $(git -C "$r" rev-parse --short HEAD)"
    echo "dir: \"$d\""
    echo "checks:"
    echo "  - {id: secrets, estado: PASS, detalle: \"x\"}"
    echo "  - {id: lint, estado: ${4:-PASS}, detalle: \"x\"}"
    echo "  - {id: tests, estado: $3, detalle: \"x\"}"
    echo "resultado: $2"
  } > "$r/.adf/gate/last-run.yaml"
}

GATE_OK='{"resultado":"PASS"}'
# json <task> <status> [layers] [cambios] [files] [gate] [validators] [prov] [extra]
json() {
  local layers="${3:-\"backend\"}" cambios="${4:-}" files="${5:-\"src/a.js\"}"
  local gate="${6:-$GATE_OK}"
  printf '{"task_id":"%s","status":"%s","layers":[%s],"cambios":[%s],"files_touched":[%s],"gate":%s,"validators":[%s],"provisionales":[%s]%s}' \
    "$1" "$2" "$layers" "$cambios" "$files" "$gate" "${7:-}" "${8:-}" "${9:-}"
}
run() { OUT=$(printf '%s' "$1" | bash "$LOG" --root "$P" - 2>&1); RC=$?; }
QA='{"name":"qa-tester","status":"approved","model":"sonnet","resumen":"npm test: 12 ok"}'
SEC='{"name":"security-reviewer","status":"approved","resumen":"sin hallazgos"}'
rejected() { [ "$RC" -eq 1 ] && printf '%s' "$OUT" | grep -qF -- "$1" && [ ! -e "$P/.claude/evidence/T-1/plan.md" ]; }

# ---------- cierre sin Validators ----------
newrepo a; fakegate "$P" PASS PASS
run "$(json T-1 approved)"
check "gate PASS, una capa: cierra approved" [ "$RC" -eq 0 ]
check "evidencia: plan.md" has "$P/.claude/evidence/T-1/plan.md" "status: approved"
check "evidencia: copia del gate" test -f "$P/.claude/evidence/T-1/gate-_root.yaml"
check "plan.md lista los Validators que no corrieron" has "$P/.claude/evidence/T-1/plan.md" "name: security-reviewer, motivo:"
check "ESTADO.md con ✅ y task_id" has "$P/.adf/ESTADO.md" "| T-1 | — | ✅ | — | T-1 |"
check "sin commit no hay certificación" test ! -e "$P/.adf/certifications/src.yaml"
check "informa la certificación pendiente" eval 'printf %s "$OUT" | grep -q -- "--certify T-1"'

run "$(json T-1 approved)"
check "no sobrescribe evidencia" eval '[ "$RC" -eq 1 ] && printf %s "$OUT" | grep -q "nunca se sobrescribe"'

# --certify
(cd "$P" && git add -A && git commit -qm feat)
OUT=$(bash "$LOG" --root "$P" --certify T-1 2>&1); RC=$?
check "--certify tras el commit" [ "$RC" -eq 0 ]
CERT="$P/.adf/certifications/src.yaml"
check "certificación: validated_by adf_gate" has "$CERT" "validated_by: adf_gate"
check "certificación: lista Validators omitidos" has "$CERT" 'validators_not_run: ["qa-tester", "security-reviewer"]'
check "certificación: commit real" has "$CERT" "commit: $(git -C "$P" rev-parse --short HEAD)"
check "certificación: tests_passed" has "$CERT" "tests_passed: true"

newrepo a2; fakegate "$P" PASS PASS
run "$(json T-1 approved)"
echo "const x = 2; // sin validar" > "$P/src/a.js"; (cd "$P" && git add -A && git commit -qm otro)
OUT=$(bash "$LOG" --root "$P" --certify T-1 2>&1); RC=$?
check "--certify rechaza contenido distinto del validado" eval '[ "$RC" -eq 1 ] && [ ! -d "$P/.adf/certifications" ]'

# ---------- el gate se lee del archivo ----------
newrepo b; fakegate "$P" FAIL FAIL
run "$(json T-1 approved)"
check "declarar PASS con archivo en FAIL se rechaza" eval '[ "$RC" -eq 2 ] && printf %s "$OUT" | grep -q "declaraste PASS"'
run "$(json T-1 approved '' '' '' '{"resultado":"FAIL"}' "$QA")"
check "gate FAIL nunca cierra approved" rejected "el gate está en FAIL"
run "$(json T-1 blocked '' '' '' '{"resultado":"FAIL"}')"
check "blocked se registra aunque falte qa-tester" [ "$RC" -eq 0 ]
check "queda 'requerido y no corrió'" has "$P/.claude/evidence/T-1/plan.md" "requerido y no corrió"
check "ESTADO.md con ❌" has "$P/.adf/ESTADO.md" "| ❌ |"

newrepo b2; fakegate "$P" PASS PASS; sed 's/^mode: full/mode: quick/' "$P/.adf/gate/last-run.yaml" > "$P/q"; cp "$P/q" "$P/.adf/gate/last-run.yaml"
run "$(json T-1 approved)"
check "gate --quick no sirve" eval '[ "$RC" -eq 2 ] && printf %s "$OUT" | grep -q "no es --full"'
fakegate "$P" PASS PASS; touch -t 203001010000 "$P/src/a.js"
run "$(json T-1 approved)"
check "archivo modificado después del gate se rechaza" eval '[ "$RC" -eq 2 ] && printf %s "$OUT" | grep -q "cambió después"'
touch "$P/src/a.js"; fakegate "$P" PASS PASS; (cd "$P" && git commit -qm nuevo --allow-empty)
run "$(json T-1 approved)"
check "gate de otro commit se rechaza" eval '[ "$RC" -eq 2 ] && printf %s "$OUT" | grep -q "otro commit"'
run "$(json T-1 approved '' '' '' null)"
check "sin gate no se aprueba" rejected "no se corrió adf_gate"

# ---------- aviso: Validator aprobado sin comandos ----------
newrepo av1; fakegate "$P" PASS PASS
run "$(json T-1 approved '' '"contrato"' '' '' "$QA")"
check "Validator aprobado sin comandos: cierra y avisa" eval '[ "$RC" -eq 0 ] && printf %s "$OUT" | grep -q "ningún comando registrado"'
newrepo av2; fakegate "$P" PASS PASS
run "$(json T-1 approved '' '"contrato"' '' '' "$QA" '' ',"comandos":[{"cmd":"npm test","exit":0,"resumen":"12 ok"}]')"
check "con comandos registrados no avisa" eval '[ "$RC" -eq 0 ] && ! printf %s "$OUT" | grep -q "ningún comando registrado"'
newrepo av3; fakegate "$P" PASS PASS
run "$(json T-1 approved)"
check "sin Validators no avisa" eval '[ "$RC" -eq 0 ] && ! printf %s "$OUT" | grep -q "ningún comando registrado"'

# ---------- Validators obligatorios ----------
newrepo c; fakegate "$P" PASS PASS
run "$(json T-1 approved '"backend","frontend"')"
check "dos capas exigen qa-tester" rejected "más de una capa"
run "$(json T-1 approved '' '"contrato"')"
check "cambio de contrato exige qa-tester" rejected "cambio: contrato"
run "$(json T-1 approved '' '"bugfix"')"
check "bugfix exige qa-tester" rejected "cambio: bugfix"
run "$(json T-1 approved '' '' '' '' '' '"cache-ttl"')"
check "provisionales exigen qa-tester" rejected "hay provisionales"
run "$(json T-1 approved '' '"auth"' '' '' "$QA")"
check "auth exige security-reviewer" rejected "cambio: auth"
run "$(json T-1 approved '"mobile"' '' '' '' "$SEC")"
check "mobile exige los dos" rejected "qa-tester es obligatorio"
run "$(json T-1 approved '' '' '"src/auth/session.js"')"
check "ruta sensible exige security-reviewer sin declararlo" rejected "ruta sensible"
run "$(json T-1 approved '' '' '"package.json"')"
check "manifiesto de dependencias exige security-reviewer" rejected "manifiesto de dependencias"
run "$(json T-1 approved '' '' '"src/AuthorCard.jsx","src/tokens.css"')"
check "'Author' y tokens de diseño no disparan security-reviewer" [ "$RC" -eq 0 ]

newrepo c2; fakegate "$P" NO_VERIFICADO NO_VERIFICADO
run "$(json T-1 approved '' '' '' '{"resultado":"NO_VERIFICADO"}')"
check "tests NO_VERIFICADO exigen qa-tester" rejected "tests o secretos sin verificar"
fakegate "$P" NO_VERIFICADO PASS NO_VERIFICADO
run "$(json T-1 approved '' '' '' '{"resultado":"NO_VERIFICADO"}')"
check "solo lint sin verificar: no aprueba sin Validator" rejected "cierra needs_review"
run "$(json T-1 needs_review '' '' '' '{"resultado":"NO_VERIFICADO"}')"
check "solo lint: needs_review sin Validator" eval '[ "$RC" -eq 0 ] && printf %s "$OUT" | grep -q "qa-tester: no aplica"'
check "ESTADO.md con ⏳" has "$P/.adf/ESTADO.md" "| ⏳ |"

newrepo c3; fakegate "$P" PASS PASS
run "$(json T-1 approved '"backend","frontend"' '"auth"' '' '' "$QA,$SEC")"
check "con los dos Validators aprueba" [ "$RC" -eq 0 ]
check "qa-report.md escrito" has "$P/.claude/evidence/T-1/qa-report.md" "npm test: 12 ok"
check "security-review.md escrito" test -f "$P/.claude/evidence/T-1/security-review.md"
run "$(json T-2 approved '' '' '' '' '{"name":"qa-tester","status":"failed"}')"
check "Validator que no aprueba impide approved" eval '[ "$RC" -eq 1 ] && printf %s "$OUT" | grep -q "no aprobó"'
run "$(json T-3 approved '' '' '' '' '' '' ',"not_run":[{"check":"e2e","motivo":"sin navegador"}]')"
check "not_run impide approved" eval '[ "$RC" -eq 1 ] && printf %s "$OUT" | grep -q "hay not_run"'

# ---------- ESTADO.md desde la plantilla ----------
newrepo d; fakegate "$P" PASS PASS; mkdir -p "$P/.adf"; cp "$ROOT/templates/ESTADO.md.template" "$P/.adf/ESTADO.md"
X=',"frente":"Pagos | v2","etapa":"API","para_ti":[{"comando":"git push","motivo":"publicar","depende":"commit"}],"frentes_extra":[{"frente":"agregar pruebas a src","espera":"humano"}]'
run "$(json T-1 needs_review '' '' '' '' '' '' "$X")"
check "fila del frente (sin '|' que rompa la tabla)" has "$P/.adf/ESTADO.md" "| Pagos / v2 | API | ⏳ | — | T-1 |"
check "fila en Para ti" has "$P/.adf/ESTADO.md" '| `git push` | publicar | commit |'
check "frente extra" has "$P/.adf/ESTADO.md" "| agregar pruebas a src | — | ⏳ | humano | — |"
check "quita las filas de plantilla" eval '! grep -qE "^\|.*\{\{" "$P/.adf/ESTADO.md"'
check "conserva ## Notas" has "$P/.adf/ESTADO.md" "## Notas"
run "$(json T-2 approved '' '' '' '' '' '' "$X")"
check "mismo frente: se actualiza, no se duplica" eval '[ "$(grep -c "^| Pagos / v2 |" "$P/.adf/ESTADO.md")" -eq 1 ] && has "$P/.adf/ESTADO.md" "| ✅ | — | T-2 |"'

# ---------- entrada hostil ----------
newrepo e; fakegate "$P" PASS PASS
run "$(json '../../fuera' approved)"
check "task_id con '..' se rechaza" eval '[ "$RC" -eq 2 ] && [ ! -e "$WORK/fuera" ]'
run "$(json T-1 approved '' '' '"../x.js"')"
check "ruta fuera de la raíz se rechaza" [ "$RC" -eq 2 ]
run '{"task_id":"T-1",'
check "JSON roto" [ "$RC" -eq 2 ]
run "$(json T-1 approved '' '' '' '' '' '' ',"provisional":["x"]')"
check "clave desconocida (typo) se rechaza" eval '[ "$RC" -eq 2 ] && printf %s "$OUT" | grep -q "clave desconocida"'
run '{"task_id":"T-1","status":"approved"}'
check "faltan campos obligatorios" [ "$RC" -eq 2 ]
run "$(json T-1 approved '' '' '' '' '' '' ',"notes":"$(touch '"$WORK"'/pwned) `id` \"comillas\" \\ fin"')"
check "texto con \$( ) y comillas no se ejecuta" eval '[ "$RC" -eq 0 ] && [ ! -e "$WORK/pwned" ] && has "$P/.claude/evidence/T-1/plan.md" "\$(touch"'

# ---------- topología B: dos repos hijos ----------
P="$WORK/f"; rm -rf "$P"; mkdir -p "$P"
for r in api web; do initrepo "$P/$r"; echo "const y = 1;" > "$P/$r/src/b.js"; done
fakegate "$P/api" PASS PASS; fakegate "$P/web" PASS PASS
G='[{"dir":"api","resultado":"PASS"},{"dir":"web","resultado":"PASS"}]'
run "$(json T-1 approved '"backend","frontend"' '' '"api/src/b.js","web/src/b.js"' "$G" "$QA")"
check "dos repos hijos: cierra" [ "$RC" -eq 0 ]
for r in api web; do (cd "$P/$r" && git add -A && git commit -qm feat); done
OUT=$(bash "$LOG" --root "$P" --certify T-1 2>&1)
check "certificación por repo hijo" eval '[ -f "$P/.adf/certifications/api_src.yaml" ] && [ -f "$P/.adf/certifications/web_src.yaml" ]'
check "rutas relativas al repo hijo" has "$P/.adf/certifications/api_src.yaml" '  - "src/b.js"'
run "$(json T-2 approved '' '' '"web/src/b.js"' '{"dir":"api","resultado":"PASS"}')"
check "archivo fuera de los dirs del gate no se aprueba" eval '[ "$RC" -ne 0 ]'

# ---------- monorepo con el gate real (--snapshot) ----------
if command -v npm >/dev/null 2>&1; then
  newrepo g
  for d in api web; do
    mkdir -p "$P/$d/node_modules"
    printf '{"scripts":{"lint":"exit 0","test":"exit 0"}}' > "$P/$d/package.json"
    echo "const z = 1;" > "$P/$d/z.js"
  done
  echo 'node_modules/' >> "$P/.gitignore"
  for d in api web; do
    bash "$GATE" --full "$P/$d" >/dev/null 2>&1
    OUT=$(bash "$LOG" --root "$P" --snapshot T-1 "$d" 2>&1); RC=$?
    check "--snapshot de $d" [ "$RC" -eq 0 ]
  done
  run "$(json T-1 approved '"backend","frontend"' '' '"api/z.js","web/z.js"' "$G" "$QA")"
  check "gate real en dos subcarpetas" [ "$RC" -eq 0 ]
else
  say "  skip gate real: npm no disponible"
fi

echo "evidence_logger: $PASS ok, $FAILS fallas"
[ "$FAILS" -eq 0 ]
