#!/usr/bin/env bash
# verify-evidence.sh (check 18 de check-adf): certificaciones y evidencia contra git, y escenarios.
ROOT=$(cd "$(dirname "$0")/../.." && pwd -P)
TMP=$(mktemp -d 2>/dev/null || mktemp -d -t adf-ve); trap 'rm -rf "$TMP"' EXIT
FAILS=0
ok()  { d=$1; shift; if "$@" >/dev/null 2>&1; then echo "ok    $d"; else echo "FAIL  $d"; FAILS=$((FAILS+1)); fi; }
nok() { d=$1; shift; if "$@" >/dev/null 2>&1; then echo "FAIL  $d (debía fallar)"; FAILS=$((FAILS+1)); else echo "ok    $d"; fi; }
VE="bash $ROOT/setup/verify-evidence.sh --project $TMP"
cd "$TMP" && git init -q . && git config user.email t@example.com && git config user.name t
ok "sin datos pasa" $VE
mkdir -p src .adf/certifications && echo x > src/a.js && git add -A >/dev/null && git commit -qm base
C=$(git rev-parse --short HEAD)
cert() { # $1 = commit, $2 = archivo tocado
  cat > .adf/certifications/src.yaml <<X
task_id: "T-1"
path: "src"
standard_applied:
  generic: []
  local: ["zz"]
scenarios_covered: ["ZZ-01"]
files_touched:
  - "$2"
tests_passed: true
gate: {resultado: PASS}
date: 2026-01-01
commit: $1
validated_by: adf_gate
X
}
mkdir -p standards && printf '# S\n## Escenarios\n- Prefijo: ZZ\n- **ZZ-01** — dado x, entonces y.\n' > standards/zz.md
printf 'test("ZZ-01 hace x")\n' > src/a.test.js; git add -A >/dev/null; git commit -qm t
C=$(git rev-parse --short HEAD)
cert "$C" src/a.js
ok "certificación coherente con git" $VE
cert deadbee src/a.js
nok "commit inexistente se rechaza" $VE
cert "$C" src/fantasma.js
nok "files_touched sin historia se rechaza" $VE
cert "$C" src/a.js
sed -i.bak 's/^scenarios_covered: .*/scenarios_covered: []/' .adf/certifications/src.yaml; rm -f .adf/certifications/src.yaml.bak
nok "escenario sin test ni motivo falla" $VE
printf 'scenarios_out:\n  - {id: "ZZ-01", motivo: "no aplica"}\n' >> .adf/certifications/src.yaml
ok "escenario fuera con motivo se informa y no falla" $VE
ok "check 18 de check-adf --project" sh -c "bash $ROOT/setup/check-adf.sh --project $TMP | grep -q '18\\.'"
echo "$FAILS fallas"; [ "$FAILS" -eq 0 ]
