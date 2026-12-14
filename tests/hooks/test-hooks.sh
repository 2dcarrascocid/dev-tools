#!/usr/bin/env bash
# Autotest de hooks/adf-hook.sh con JSON de eventos simulados.
ROOT=$(cd "$(dirname "$0")/../.." && pwd -P)
TMP=$(mktemp -d 2>/dev/null || mktemp -d -t adf-hooks)
trap 'rm -rf "$TMP"' EXIT
FAILS=0
H="bash $ROOT/hooks/adf-hook.sh"
rc() { printf '%s' "$2" | $H $1 >/dev/null 2>&1; echo $?; }
t() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAIL  $1 (esperaba $2, fue $3)"; FAILS=$((FAILS+1)); fi; }
j() { printf '{"hook_event_name":"PreToolUse","tool_name":"Write","tool_input":{"file_path":"%s","content":"x"}}' "$1"; }
t "bloquea .env" 2 "$(rc pre-edit "$(j /p/app/.env)")"
t "bloquea .env.production" 2 "$(rc pre-edit "$(j /p/app/.env.production)")"
t "permite .env.example" 0 "$(rc pre-edit "$(j /p/app/.env.example)")"
t "permite .env.tpl (solo referencias)" 0 "$(rc pre-edit "$(j /p/app/.env.tpl)")"
t "bloquea llave .pem" 2 "$(rc pre-edit "$(j /p/app/server.pem)")"
t "bloquea agents/dist" 2 "$(rc pre-edit "$(j /p/tk/agents/dist/claude/x.md)")"
t "bloquea tools/dev-toolkit" 2 "$(rc pre-edit "$(j /p/app/tools/dev-toolkit/setup/link.sh)")"
t "permite código normal" 0 "$(rc pre-edit "$(j /p/app/src/a.js)")"
t "ruta de Windows con barras invertidas" 2 "$(rc pre-edit "$(j 'C:\\p\\app\\tools\\dev-toolkit\\x.sh')")"
t "gemini (write_file con path)" 2 "$(rc pre-edit '{"tool_name":"write_file","tool_input":{"path":"/p/.env"}}')"
t "ADF_HOOKS=off lo apaga" 0 "$(printf '%s' "$(j /p/.env)" | ADF_HOOKS=off $H pre-edit >/dev/null 2>&1; echo $?)"
t "post-edit sin eslint: no molesta" 0 "$(rc post-edit "$(j "$TMP/a.js")")"
# stop
P="$TMP/proj"; mkdir -p "$P/.adf/findings"; (cd "$P" && git init -q .)
finding() { # $1 = línea extra (test_result)
  printf -- '---\nid: FND-001\ntask_id: T-1\ndescripcion: x\nseveridad: low\nstatus: resolved\nprueba_regresion: reg.test.js\ncandidato_standard: no\n%s---\n\n## Síntoma\nx\n\n## Causa raíz\nx\n\n## Corrección\nx\n' "$1" > "$P/.adf/findings/FND-001.md"
}
echo x > "$P/reg.test.js"
finding ''   # resolved sin test_result: check-adf en rojo
JS_PLAIN='{"cwd":"'$P'"}'; JS_ACTIVE='{"cwd":"'$P'","stop_hook_active":true}'; JS_OUT='{"cwd":"'$TMP'"}'
t "stop con adf check en rojo: sigue trabajando" 2 "$(rc stop "$JS_PLAIN")"
t "stop con stop_hook_active: no entra en bucle" 0 "$(rc stop "$JS_ACTIVE")"
finding 'test_result: ok
'
t "stop con adf check en verde" 0 "$(rc stop "$JS_PLAIN")"
t "stop fuera de un proyecto ADF" 0 "$(rc stop "$JS_OUT")"
t "nada por stdout" "" "$(printf '%s' "$(j /p/.env)" | $H pre-edit 2>/dev/null)"
echo "$FAILS fallas"; [ "$FAILS" -eq 0 ]
