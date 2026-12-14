#!/usr/bin/env bash
# Autotest de setup/link.sh en un proyecto temporal: skills de Claude Code a un
# nivel, ignoradas por git, regla de orquestación una sola vez y sin pisar nada.
ROOT=$(cd "$(dirname "$0")/../.." && pwd -P)
TMP=$(mktemp -d 2>/dev/null || mktemp -d -t adf-link)
trap 'rm -rf "$TMP"' EXIT
FAILS=0
check() { # $1 descripción, resto: comando
  d=$1; shift
  if "$@" >/dev/null 2>&1; then echo "ok    $d"; else echo "FAIL  $d"; FAILS=$((FAILS + 1)); fi
}

cd "$TMP" && git init -q . && mkdir -p tools/dev-toolkit .claude/skills/role_eval .claude/commands
(cd "$ROOT" && tar cf - agents setup skills/*/SKILL.md commands templates) | (cd tools/dev-toolkit && tar xf -)
echo 'propia' > .claude/skills/role_eval/SKILL.md
ln -s ../../tools/dev-toolkit/commands/README.md .claude/commands/README.md

check "link.sh corre" bash tools/dev-toolkit/setup/link.sh --no-gate
check "link.sh se puede repetir" bash tools/dev-toolkit/setup/link.sh --no-gate
for d in tools/dev-toolkit/skills/*/; do
  s=$(basename "$d")
  [ "$s" = role_eval ] && continue
  check "skill $s a un nivel" test -f ".claude/skills/$s/SKILL.md"
  check "skill $s ignorada por git" git check-ignore -q ".claude/skills/$s"
done
check "no pisa una skill propia" grep -qx propia .claude/skills/role_eval/SKILL.md
check "no ignora la skill propia" sh -c '! git check-ignore -q .claude/skills/role_eval/SKILL.md'
check "quita el comando /README" test ! -e .claude/commands/README.md
check "mantiene /new-task" test -f .claude/commands/new-task.md
check "regla de orquestación una sola vez" test "$(grep -c 'dev-tools:orquestacion' PROJECT.md)" = 1

# ---------- Hook SessionStart ----------
S=.claude/settings.local.json
check "instala el hook SessionStart" grep -q 'dev-toolkit/setup/session-start.sh' "$S"
check "settings.local.json es JSON válido" node -e 'JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"))' "$S"
check "no duplica el hook al repetir" test "$(grep -c 'session-start.sh' "$S")" = 1
printf '{"permissions":{"allow":["Bash(ls)"]},"hooks":{"SessionStart":[{"hooks":[{"type":"command","command":"echo mio"}]}]}}' > "$S"
bash tools/dev-toolkit/setup/link.sh --no-gate >/dev/null 2>&1
check "conserva permisos y hooks propios" sh -c "grep -q 'Bash(ls)' $S && grep -q 'echo mio' $S && grep -q session-start.sh $S"
echo '{ roto' > "$S"; bash tools/dev-toolkit/setup/link.sh --no-gate >/dev/null 2>&1
check "JSON ilegible: no se toca" grep -qx '{ roto' "$S"
rm -f "$S"; bash tools/dev-toolkit/setup/link.sh --no-gate --no-session-hook >/dev/null 2>&1
check "--no-session-hook no instala nada" test ! -e "$S"

# ---------- Archivos de contexto propios ----------
check "crea CLAUDE.md como enlace a PROJECT.md" test "$(readlink CLAUDE.md)" = PROJECT.md
rm -f CLAUDE.md GEMINI.md AGENTS.md
echo 'mis instrucciones' > CLAUDE.md; echo 'mis agentes' > otro.md; ln -s otro.md AGENTS.md
OUT=$(bash tools/dev-toolkit/setup/link.sh --no-gate --no-session-hook 2>&1)
check "no pisa un CLAUDE.md propio" sh -c 'test ! -L CLAUDE.md && grep -qx "mis instrucciones" CLAUDE.md'
check "no repunta un AGENTS.md enlazado a otro archivo" test "$(readlink AGENTS.md)" = otro.md
check "crea el que faltaba" test "$(readlink GEMINI.md)" = PROJECT.md
check "avisa lo que no tocó" sh -c 'printf "%s" "$1" | grep -q "no se tocaron: CLAUDE.md AGENTS.md"' _ "$OUT"

# ---------- Hooks de Gemini y Copilot ----------
rm -rf .gemini .github/hooks; bash tools/dev-toolkit/setup/link.sh --no-gate >/dev/null 2>&1
check "Copilot: instala .github/hooks/adf-session.json" grep -q '"sessionStart"' .github/hooks/adf-session.json
check "Copilot: JSON válido" node -e 'JSON.parse(require("fs").readFileSync(".github/hooks/adf-session.json","utf8"))'
check "Copilot: queda fuera de git (info/exclude)" sh -c 'git check-ignore -q .github/hooks/adf-session.json'
check "Gemini: instala SessionStart en .gemini/settings.json" grep -q 'session-start.sh --quiet' .gemini/settings.json
check "Gemini: no duplica al repetir" test "$(grep -c 'session-start.sh' .gemini/settings.json)" = 1
printf '{"theme":"x","hooks":{"SessionStart":[{"hooks":[{"type":"command","command":"echo mio"}]}]}}' > .gemini/settings.json
bash tools/dev-toolkit/setup/link.sh --no-gate >/dev/null 2>&1
check "Gemini: conserva lo propio" sh -c "grep -q 'theme' .gemini/settings.json && grep -q 'echo mio' .gemini/settings.json && grep -q session-start.sh .gemini/settings.json"
echo '{ roto' > .gemini/settings.json; bash tools/dev-toolkit/setup/link.sh --no-gate >/dev/null 2>&1
check "Gemini: JSON ilegible no se toca" grep -qx '{ roto' .gemini/settings.json
rm -rf .gemini .github/hooks; bash tools/dev-toolkit/setup/link.sh --no-gate --no-session-hook >/dev/null 2>&1
check "--no-session-hook tampoco instala Gemini/Copilot" sh -c 'test ! -e .gemini/settings.json && test ! -e .github/hooks/adf-session.json'
out="$(cd tools/dev-toolkit && ADF_AUTO_UPDATE=0 DEVPANEL_OFF=1 bash setup/session-start.sh --quiet 2>&1)"
check "session-start --quiet no imprime nada" test -z "$out"

echo "$FAILS fallas"
[ "$FAILS" -eq 0 ]
