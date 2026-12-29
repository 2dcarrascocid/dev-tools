#!/usr/bin/env bash
# Pruebas de azdo_core: unitarias en Node (API simulada) y del comando `setup` en bash.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
cd "$ROOT" || exit 1
. setup/node.sh
adf_node_require 18 "las pruebas de azdo" || exit 1
FAIL=0
bash setup/node.sh --test tests/azdo/test-azdo.mjs tests/azdo/test-wiki.mjs tests/azdo/test-dashboard.mjs tests/azdo/test-testplan.mjs || FAIL=1

# setup sin terminal: debe negarse sin escribir nada ni colgarse
H="$(mktemp -d)"; trap 'rm -rf "$H"' EXIT
out="$(ADF_HOME="$H/home" bash skills/azdo_core/azdo.sh setup --org https://dev.azure.com/x --proyecto p </dev/null 2>&1)"; rc=$?
[ "$rc" -eq 2 ] && echo "$out" | grep -q "terminal interactiva" && [ ! -e "$H/home/azdo.env" ] \
  && echo "  ok  setup sin terminal se niega" || { echo "  FAIL setup sin terminal (rc=$rc)"; FAIL=1; }
# aviso: avisa si falta el PAT y calla si no hay remoto de Azure o ya hay credencial
R="$(mktemp -d)"; git -C "$R" init -q; git -C "$R" remote add origin https://u@dev.azure.com/org/proy/_git/repo
o1="$(cd "$R" && env -u AZURE_DEVOPS_EXT_PAT ADF_HOME="$H/home" bash "$OLDPWD/skills/azdo_core/azdo.sh" aviso 2>&1)"
o2="$(cd "$R" && AZURE_DEVOPS_EXT_PAT=x ADF_HOME="$H/home" bash "$OLDPWD/skills/azdo_core/azdo.sh" aviso 2>&1)"
git -C "$R" remote set-url origin https://github.com/a/b.git
o3="$(cd "$R" && env -u AZURE_DEVOPS_EXT_PAT ADF_HOME="$H/home" bash "$OLDPWD/skills/azdo_core/azdo.sh" aviso 2>&1)"
echo "$o1" | grep -q "adf azdo setup" && [ -z "$o2" ] && [ -z "$o3" ] \
  && echo "  ok  aviso solo si es Azure y falta el PAT" || { echo "  FAIL aviso ($o1|$o2|$o3)"; FAIL=1; }
rm -rf "$R"
# comando desconocido y help
bash skills/azdo_core/azdo.sh nada >/dev/null 2>&1; [ $? -eq 2 ] && echo "  ok  comando desconocido -> 2" || { echo "  FAIL comando desconocido"; FAIL=1; }
bash skills/azdo_core/azdo.sh help | grep -q "adf azdo" && echo "  ok  help" || { echo "  FAIL help"; FAIL=1; }
exit $FAIL
