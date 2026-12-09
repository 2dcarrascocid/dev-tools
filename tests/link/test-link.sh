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

echo "$FAILS fallas"
[ "$FAILS" -eq 0 ]
