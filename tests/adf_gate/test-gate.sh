#!/usr/bin/env bash
# Autotest de skills/adf_gate/adf_gate.sh y setup/install-gate.sh con repos
# temporales (nada se escribe en el toolkit ni en ningún proyecto). Cubre los
# casos que rompieron la puerta en su validación: evasión por comentario,
# nombres no ASCII o con guion inicial, archivos grandes, exit de eslint,
# hook que ejecutaba un script plantado en el repo.
#
# Los secretos de prueba se arman al correr (concatenando partes), para que el
# repo no contenga ningún token con formato real.
#
# Uso: bash tests/adf_gate/test-gate.sh [-q]   (sale 1 si algún caso falla)
# Compatible con bash 3.2, Git Bash y Linux.

ROOT=$(cd "$(dirname "$0")/../.." && pwd -P)
GATE="$ROOT/skills/adf_gate/adf_gate.sh"
INSTALL="$ROOT/setup/install-gate.sh"
QUIET=0; [ "${1:-}" = "-q" ] && QUIET=1
WORK=$(mktemp -d 2>/dev/null || mktemp -d -t adf-gate-test)
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAILS=0

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

say() { [ "$QUIET" -eq 1 ] || echo "$1"; }
ok() { PASS=$((PASS + 1)); say "  ok   $1"; }
bad() { FAILS=$((FAILS + 1)); echo "FALLA: $1"; }
rep() { printf "%${2}s" "" | tr ' ' "$1"; }

AKEY="AKIA""$(rep Q 16)"                      # formato AWS armado en runtime
AWS_DOC="AKIA""IOSFODNN7EXAMPLE"              # clave de ejemplo oficial: placeholder

newrepo() { # nombre
  rm -rf "$WORK/$1"; mkdir -p "$WORK/$1"
  (cd "$WORK/$1" && git init -q && git config user.email t@t && git config user.name t && git config core.autocrlf false)
}
# gate <dir> <args...>: guarda salida en $OUT y código en $RC
gate() { local d="$1"; shift; OUT=$(bash "$GATE" "$@" --no-write "$d" 2>"$WORK/err"); RC=$?; }
expect() { # descripción código_esperado texto_esperado
  if [ "$RC" -eq "$2" ] && { [ -z "$3" ] || printf '%s' "$OUT" | grep -qE -- "$3"; }; then ok "$1"
  else bad "$1 (rc=$RC, esperado $2 / '$3')"; printf '%s\n' "$OUT" | sed 's/^/      /' | head -12; fi
}

# ---------- secretos ----------
# Un solo repo y una sola corrida para todos los casos de detección: en Git Bash
# cada corrida cuesta segundos, así que se verifica por archivo en la salida.
newrepo s; cd "$WORK/s"
listed() { printf '%s\n' "$OUT" | grep -qF -- "    $1:"; }   # ¿el archivo figura en los hallazgos?
echo "const k = \"$AKEY\";" > hit.js
echo "const x = 1;" > clean.js
echo "k=$AKEY # example" > comment.js
echo "k=$AKEY # EJEMPLO" > upper.js
echo "k=$AWS_DOC" > awsdoc.js
echo "u=\`https://\${user}:\${pass}@host\`; t=process.env.TOKEN" > interp.js
echo "CLASS=disk-usage-monitoring-dashboard-component" > disk.js
echo "token = \"$(rep m 24)\"" > assign.js
echo "$AKEY" > "señal ñ.txt"; echo "$AKEY" > -rf.txt; echo "$AKEY" > "con espacio.txt"
echo "X=1" > .env; echo "X=" > .env.example
git add -A
gate . --quick --checks secrets
expect "secretos staged: FAIL" 1 "aws-access-key"
printf '%s' "$OUT" | grep -q "$AKEY" && bad "el valor del secreto se imprimió"
listed hit.js         && ok "secreto en código se detecta"                     || bad "hit.js no detectado"
listed clean.js       && bad "falso positivo en archivo limpio"                 || ok "archivo limpio: sin hallazgo"
listed comment.js     && ok "comentario '# example' no oculta el secreto"       || bad "comment.js evadió el gate"
listed upper.js       && ok "'# EJEMPLO' en mayúsculas no oculta el secreto"    || bad "upper.js evadió el gate"
listed awsdoc.js      && bad "clave de ejemplo oficial marcada como secreto"    || ok "clave de ejemplo oficial: placeholder"
listed interp.js      && bad "interpolación/process.env marcada como secreto"   || ok "interpolación y process.env no son secretos"
listed disk.js        && bad "sk- dentro de un identificador marcado"           || ok "sk- dentro de un identificador no es clave"
listed assign.js      && ok "asignación literal a nombre sensible"              || bad "assign.js no detectado"
if listed "señal ñ.txt" && listed "-rf.txt" && listed "con espacio.txt"; then ok "nombres con tilde, espacio y guion inicial se escanean"
else bad "nombres especiales no escaneados"; fi
grep -qi "unknown option" "$WORK/err" && bad "dirname falla con un nombre que empieza con '-'"
printf '%s\n' "$OUT" | grep -qE '^    \.env  env-versionado' && ok ".env versionado: FAIL" || bad ".env no detectado"
printf '%s\n' "$OUT" | grep -qE '^    \.env\.example' && bad ".env.example marcado" || ok ".env.example: no cuenta"

# clave entre comillas (JSON): el placeholder se reconoce y el secreto real no se escapa
newrepo j; cd "$WORK/j"; echo '{"password": "<pon-tu-clave-aqui-1234>"}' > ph.json; git add -A
gate . --quick --checks secrets;                  expect "JSON con placeholder: PASS" 0 "PASS"
echo "{\"password\": \"$(rep m 24)\"}" > real.json; git add -A
gate . --quick --checks secrets;                  expect "JSON con secreto: FAIL" 1 "real.json"

# .env.tpl de `devkit secrets`: se versiona solo si todo son referencias op://.
newrepo tpl; cd "$WORK/tpl"
printf '# refs\nA_TOKEN=op://boveda-dev/api/token\nexport B_PASSWORD="op://Boveda Dev/db/admin/password"\n' > .env.tpl
git add -f .env.tpl; gate . --quick --checks secrets
expect ".env.tpl solo con referencias: PASS" 0 "PASS"
for mala in 'B_URL=literal-inventado' 'B_URL=op://boveda-dev/api' 'B_URL=op://${V}/a/b' 'B_URL=op://a/b/c d=e'; do
  printf 'A_TOKEN=op://boveda-dev/api/token\n%s\n' "$mala" > .env.tpl
  git add -f .env.tpl; gate . --quick --checks secrets
  expect ".env.tpl con '$mala': FAIL" 1 "env-versionado"
done

newrepo c; cd "$WORK/c"; echo "const x = 1;" > a.js; git add -A
gate . --quick --checks secrets;                  expect "sin secreto: PASS" 0 "PASS"
mkdir -p api web; echo "k=$AKEY" > api/in.js; echo "k=$AKEY" > web/out.js; git add -A
gate api --quick --checks secrets
if [ "$RC" -eq 1 ] && printf '%s' "$OUT" | grep -q 'in.js' && ! printf '%s' "$OUT" | grep -q 'out.js'; then
  ok "subcarpeta de monorepo: solo escanea lo suyo"
else bad "subcarpeta de monorepo (rc=$RC)"; fi

newrepo b; cd "$WORK/b"
head -c 1100000 /dev/zero | tr '\0' a > big.txt; printf 'x=%s\0' "$AKEY" > nulbyte.txt; git add -A
gate . --quick --checks secrets;                  expect ">1 MiB y binarios (NUL): NO_VERIFICADO, no PASS" 0 "1 MiB: 1.*binarios: 1"
gate . --quick --checks secrets --strict;         expect "--strict bloquea NO_VERIFICADO" 3 "NO_VERIFICADO"

# ---------- lint ----------
newrepo l; cd "$WORK/l"; mkdir -p node_modules/.bin
echo '{"name":"x"}' > package.json
printf '#!/bin/sh\nfor a in "$@"; do case "$a" in *bad*) echo lint-error; exit 1;; esac; done; exit 0\n' > node_modules/.bin/eslint
chmod +x node_modules/.bin/eslint
echo x > "ok file.js"; echo x > bad.js; git add package.json "ok file.js" bad.js
gate . --quick --checks lint;                     expect "eslint exit 1: FAIL (no se esconde tras xargs)" 1 "FAIL"
git reset -q bad.js
gate . --quick --checks lint;                     expect "eslint ok con espacios en el nombre: PASS" 0 "PASS"
printf '#!/bin/sh\nexit 2\n' > node_modules/.bin/eslint; git add bad.js
gate . --quick --checks lint;                     expect "eslint exit 2: NO_VERIFICADO" 0 "NO_VERIFICADO"
rm -rf node_modules
gate . --quick --checks lint;                     expect "sin eslint local: NO_VERIFICADO" 0 "NO_VERIFICADO"
newrepo n; cd "$WORK/n"; echo hi > README.md; git add -A
gate . --quick --checks lint;                     expect "sin package.json: stack no soportado, NO_VERIFICADO" 0 "no soportado"

# ---------- full y yaml ----------
newrepo f; cd "$WORK/f"; echo '{"name":"x","scripts":{"test":"echo \"Error: no test specified\" && exit 1"}}' > package.json
git add -A; git commit -qm init 2>/dev/null
gate . --full;                                    expect "--full sin scripts reales: NO_VERIFICADO" 0 "NO_VERIFICADO"
gate . --full --strict;                           expect "--full --strict: exit 3" 3 ""
gate . --bogus;                                   expect "argumento desconocido: exit 2" 2 ""
gate . --checks foo;                              expect "check desconocido: exit 2" 2 ""
bash "$GATE" --quick --checks secrets . >/dev/null 2>&1
if [ -f .adf/gate/last-run.yaml ] && grep -q '^resultado: ' .adf/gate/last-run.yaml && grep -q '^version: 1' .adf/gate/last-run.yaml; then
  ok "last-run.yaml escrito (version, resultado)"
else bad "last-run.yaml ausente o incompleto"; fi
if command -v npm >/dev/null 2>&1; then
  mkdir -p node_modules; echo '{"name":"x","scripts":{"test":"exit 1"}}' > package.json
  gate . --full --checks tests;                   expect "npm test que falla: FAIL" 1 "FAIL"
  echo '{"name":"x","scripts":{"test":"exit 0"}}' > package.json
  gate . --full --checks tests;                   expect "npm test que pasa: PASS" 0 "PASS"
else say "  skip npm no disponible: casos de tests"; fi

# ---------- hook ----------
newrepo h; cd "$WORK/h"
bash "$INSTALL" . >/dev/null; bash "$INSTALL" . >/dev/null
sh -n .git/hooks/pre-commit 2>"$WORK/err" && ok "el hook generado es sh válido" || bad "error de sintaxis en el hook: $(head -n 1 "$WORK/err")"
[ "$(grep -c 'adf-gate:start' .git/hooks/pre-commit)" -eq 1 ] && ok "install-gate idempotente (un solo bloque)" || bad "bloque duplicado"
echo "k=$AKEY" > s.txt; git add s.txt
git commit -qm x >/dev/null 2>&1; [ "$(git rev-list --count HEAD 2>/dev/null || echo 0)" -eq 0 ] && ok "hook bloquea el commit con secreto" || bad "el hook dejó pasar un secreto"
git reset -q; echo hola > s.txt; git add s.txt; git commit -qm y >/dev/null 2>&1
[ "$(git rev-list --count HEAD 2>/dev/null || echo 0)" -eq 1 ] && ok "hook deja pasar un commit limpio" || bad "el hook bloqueó un commit limpio"
mkdir -p tools/dev-toolkit/skills/adf_gate
printf '#!/bin/sh\necho PLANTED > pwned.txt\nexit 0\n' > tools/dev-toolkit/skills/adf_gate/adf_gate.sh
echo "k=$AKEY" > t.txt; git add t.txt; git commit -qm z >/dev/null 2>&1
if [ -f pwned.txt ]; then bad "el hook ejecutó un adf_gate.sh plantado dentro del repo"
elif [ "$(git rev-list --count HEAD)" -eq 1 ]; then ok "script plantado en el repo no se ejecuta; el secreto sigue bloqueado"
else bad "commit con secreto pasó"; fi
git reset -q; rm -f t.txt
sed 's|^  ADF_GATE="${ADF_GATE_PATH:-.*}"|  ADF_GATE="${ADF_GATE_PATH:-/no/existe/adf_gate.sh}"|' .git/hooks/pre-commit > "$WORK/hook" && cp "$WORK/hook" .git/hooks/pre-commit  # sin sed -i (BSD)
echo a > u.txt; git add u.txt; git commit -qm w >/dev/null 2>&1
[ "$(git rev-list --count HEAD)" -eq 2 ] && ok "toolkit ausente: avisa y deja pasar" || bad "toolkit ausente bloqueó el commit"
echo b > v.txt; git add v.txt; ADF_GATE_REQUIRED=1 git commit -qm v >/dev/null 2>&1
[ "$(git rev-list --count HEAD)" -eq 2 ] && ok "ADF_GATE_REQUIRED=1 bloquea si falta el toolkit" || bad "REQUIRED no bloqueó"
git reset -q; rm -f u.txt v.txt
bash "$INSTALL" --uninstall . >/dev/null
[ ! -f .git/hooks/pre-commit ] && ok "--uninstall quita el hook (sin otro contenido)" || bad "uninstall dejó el hook"
newrepo c; cd "$WORK/c"
printf '#!/bin/sh\necho EXISTENTE\nexit 0\n' > .git/hooks/pre-commit
bash "$INSTALL" . >/dev/null; echo a > a.txt; git add a.txt
git commit -qm c 2>&1 | grep -q EXISTENTE && ok "encadena el pre-commit existente" || bad "no encadenó el hook existente"
bash "$INSTALL" --uninstall . >/dev/null; grep -q EXISTENTE .git/hooks/pre-commit && ! grep -q adf-gate .git/hooks/pre-commit \
  && ok "--uninstall conserva el hook existente" || bad "uninstall dañó el hook existente"
printf '#!/usr/bin/env node\nconsole.log(1)\n' > .git/hooks/pre-commit
bash "$INSTALL" . >/dev/null 2>&1; [ $? -ne 0 ] && ! grep -q adf-gate .git/hooks/pre-commit && ok "hook de otro intérprete: no se toca" || bad "tocó un hook node"

cd "$ROOT"
echo "adf_gate: $PASS ok, $FAILS fallas"
[ "$FAILS" -eq 0 ]
