#!/usr/bin/env bash
# Check denylist de adf_gate y su integración con el hook pre-commit.
# Uso: bash tests/adf_gate/test-denylist.sh
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
GATE="$ROOT/skills/adf_gate/adf_gate.sh"
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
export HOME="$W/home"; mkdir -p "$HOME"; unset ADF_DENYLIST
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL $1"; }

R="$W/repo"; mkdir -p "$R"; ( cd "$R" && git init -q . && git config user.email t@t && git config user.name t )
DENY="$W/deny.txt"
printf '# términos\nProyectoSecreto\n\n  \nAcme.Corp\r\n' > "$DENY"
g() { ( cd "$R" && ADF_DENYLIST="$DENY" bash "$GATE" --no-write "$@" "$R" 2>&1 ); }

# ---- sin denylist ----
out="$( cd "$R" && echo hola > a.txt && git add a.txt && bash "$GATE" --no-write --quick "$R" 2>&1 )"; rc=$?
echo "$out" | grep -q denylist && bad "sin denylist: no debe aparecer el check" || ok "sin denylist el check no se agrega solo"
out="$(g --quick --checks denylist)"; rc=$?
rm -f "$DENY.no"; out="$( cd "$R" && ADF_DENYLIST="$W/no-existe" bash "$GATE" --no-write --quick --checks denylist "$R" 2>&1 )"
echo "$out" | grep -q 'NO_VERIFICADO' && echo "$out" | grep -q 'no hay denylist' && ok "pedida y sin archivo → NO_VERIFICADO" || bad "pedida y sin archivo ($out)"

# ---- limpio ----
out="$(g --quick)"; rc=$?
[ $rc -eq 0 ] && echo "$out" | grep -qE 'denylist +PASS' && ok "contenido limpio → PASS (entra sola)" || bad "limpio ($out)"

# ---- contenido ----
( cd "$R" && printf 'linea1\nsoy del PROYECTOSECRETO aqui\n' > b.txt && git add b.txt )
out="$(g --quick)"; rc=$?
[ $rc -eq 1 ] && echo "$out" | grep -qE 'denylist +FAIL' && ok "coincidencia (sin distinguir mayúsculas) → FAIL" || bad "contenido ($out)"
echo "$out" | grep -q 'b.txt:2' && ok "informa archivo:línea" || bad "informa archivo:línea ($out)"
echo "$out" | grep -qi 'proyectosecreto' && bad "NO debe repetir el término" || ok "no repite el término"
( cd "$R" && git reset -q b.txt && rm b.txt )

# ---- nombre de archivo ----
( cd "$R" && echo x > acme.corp-notas.txt && git add acme.corp-notas.txt )
out="$(g --quick)"; rc=$?
[ $rc -eq 1 ] && echo "$out" | grep -q 'nombre de archivo' && ok "nombre de archivo con el término → FAIL" || bad "nombre ($out)"
( cd "$R" && git reset -q acme.corp-notas.txt && rm acme.corp-notas.txt )

# ---- término literal, no regex ----
( cd "$R" && echo 'AcmeXCorp' > c.txt && git add c.txt )
out="$(g --quick)"; [ $? -eq 0 ] && ok "el punto no es comodín (Acme.Corp no casa con AcmeXCorp)" || bad "regex ($out)"
( cd "$R" && git reset -q c.txt && rm c.txt )

# ---- --full ----
( cd "$R" && echo 'Acme.Corp' > d.txt && git add d.txt && git -c user.email=t@t -c user.name=t commit -qm x --no-verify )
out="$(g --full --checks denylist)"; rc=$?
[ $rc -eq 1 ] && echo "$out" | grep -q 'd.txt:1' && ok "--full revisa todo lo versionado" || bad "--full ($out)"

# ---- denylist vacía ----
: > "$DENY"; printf '# solo comentarios\n' >> "$DENY"
out="$(g --quick --checks denylist)"
echo "$out" | grep -q 'vacía' && ok "denylist vacía → NO_VERIFICADO" || bad "vacía ($out)"

# ---- hook pre-commit ----
printf 'ProyectoSecreto\n' > "$DENY"
bash "$ROOT/setup/install-gate.sh" "$R" >/dev/null 2>&1
( cd "$R" && git rm -q --cached d.txt && rm d.txt && echo 'datos de ProyectoSecreto' > e.txt && git add e.txt )
out="$( cd "$R" && ADF_DENYLIST="$DENY" git commit -qm "con termino" 2>&1 )"; rc=$?
[ $rc -ne 0 ] && echo "$out" | grep -q 'commit bloqueado' && ok "el hook bloquea el commit" || bad "hook bloquea ($out)"
rm -f "$DENY"; : > "$W/vacio"
out="$( cd "$R" && ADF_DENYLIST="$W/no-existe" git commit -qm "sin denylist" 2>&1 )"; rc=$?
[ $rc -eq 0 ] && ok "sin denylist, el hook deja pasar" || bad "sin denylist ($out)"

echo; echo "$PASS ok, $FAIL fallos"; [ "$FAIL" -eq 0 ]
