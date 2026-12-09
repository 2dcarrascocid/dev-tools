#!/usr/bin/env bash
# El devpanel expone el estado de actualización que escribe check-update.sh y lo sanea.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
FAIL=0
upd() { ADF_HOME="$T" node "$ROOT/devpanel/server.js" --json 2>/dev/null | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>console.log(JSON.stringify(JSON.parse(s).update)))'; }
expect() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAIL  $1: esperado $2, salió $3"; FAIL=1; fi; }

expect "sin caché → null" null "$(upd)"
echo '{"current":"1.0.0","latest":"1.1.0","level":"minor","applied":""}' > "$T/update-check.json"
expect "minor pendiente" '{"current":"1.0.0","latest":"1.1.0","level":"minor","applied":""}' "$(upd)"
echo '{"current":"1.0.0","latest":"1.0.0","level":"none","applied":""}' > "$T/update-check.json"
expect "al día → null" null "$(upd)"
echo '{"current":"1.0.1","latest":"1.0.1","level":"none","applied":"v1.0.1"}' > "$T/update-check.json"
expect "aplicada" '{"current":"1.0.1","latest":"1.0.1","level":"none","applied":"v1.0.1"}' "$(upd)"
echo '{"level":"<script>","applied":"<img onerror=x>"}' > "$T/update-check.json"
expect "valores saneados" '{"current":"","latest":"","level":"none","applied":"imgonerrorx"}' "$(upd)"
echo 'no es json' > "$T/update-check.json"
expect "JSON roto → null" null "$(upd)"
exit $FAIL
