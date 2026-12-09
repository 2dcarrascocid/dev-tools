#!/usr/bin/env bash
# Escanea el propio repo con la puerta (check secrets). Los casos sembrados de role_eval
# (skills/role_eval/cases/) y el proyecto del banco (tests/banco/proyecto/) contienen secretos falsos a propósito y se excluyen.
ROOT=$(cd "$(dirname "$0")/../.." && pwd -P)
out=$(bash "$ROOT/skills/adf_gate/adf_gate.sh" --full --checks secrets --no-write "$ROOT" 2>&1)
hits=$(printf '%s\n' "$out" | grep -E '^    [^ ].*:[0-9]+  ' | grep -v -e 'skills/role_eval/cases/' -e 'tests/banco/proyecto/')
if [ -n "$hits" ]; then echo "Secretos en el repo:"; echo "$hits"; exit 1; fi
echo "ok: sin secretos fuera de los casos sembrados de role_eval"
