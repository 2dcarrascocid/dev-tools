#!/usr/bin/env bash
# link.sh instala los hooks de política de Claude Code y Gemini CLI fusionando JSON, sin pisar nada.
ROOT=$(cd "$(dirname "$0")/../.." && pwd -P)
command -v node >/dev/null 2>&1 || { echo "SKIP: falta node"; exit 0; }
TMP=$(mktemp -d 2>/dev/null || mktemp -d -t adf-lh); trap 'rm -rf "$TMP"' EXIT
FAILS=0
check() { d=$1; shift; if "$@" >/dev/null 2>&1; then echo "ok    $d"; else echo "FAIL  $d"; FAILS=$((FAILS+1)); fi; }
cd "$TMP" && git init -q . && mkdir -p tools/dev-toolkit .claude
(cd "$ROOT" && tar cf - --exclude=.git --exclude=node_modules agents setup skills commands templates profiles hooks standards VERSION 2>/dev/null) | (cd tools/dev-toolkit && tar xf -)
echo '{"permissions":{"allow":["Bash(ls)"]},"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"echo propio"}]}]}}' > .claude/settings.json
LINK="bash tools/dev-toolkit/setup/link.sh --no-gate --no-session-hook"
check "link corre" $LINK
check "claude: hooks ADF instalados" grep -q adf-hook.sh .claude/settings.json
check "claude: conserva permisos propios" grep -q '"Bash(ls)"' .claude/settings.json
check "claude: conserva el hook propio" grep -q 'echo propio' .claude/settings.json
check "gemini: hooks instalados" grep -q adf-hook.sh .gemini/settings.json
n=$(grep -c 'adf-hook.sh' .claude/settings.json)
check "idempotente" sh -c "$LINK >/dev/null && test \$(grep -c adf-hook.sh .claude/settings.json) = $n"
check "JSON válido tras fusionar" node -e 'JSON.parse(require("fs").readFileSync(".claude/settings.json","utf8"))'
echo '{ roto' > .gemini/settings.json
check "JSON ilegible: no se toca y avisa" sh -c "$LINK 2>&1 | grep -q 'no es JSON válido' && grep -q '{ roto' .gemini/settings.json"
rm -f .claude/settings.json .gemini/settings.json
check "--no-cli-hooks no instala" sh -c "$LINK --no-cli-hooks >/dev/null && test ! -e .claude/settings.json"
echo "$FAILS fallas"; [ "$FAILS" -eq 0 ]
