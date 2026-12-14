#!/usr/bin/env bash
# El devpanel nombra el proyecto por su repo (sin .git) y reconoce worktrees.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
T="$(mktemp -d)"; T="$(cd "$T" && pwd -P)"; trap 'rm -rf "$T"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
# shellcheck source=devpanel/shell/devpanel.sh
. "$ROOT/devpanel/shell/devpanel.sh"
FAIL=0
expect() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAIL  $1: esperado $2, salió $3"; FAIL=1; fi; }
detect() { ( cd "$1" && _devpanel_detect_project ); }

git init -q "$T/carpeta"
for url in https://github.com/u/mi-app.git git@github.com:u/mi-app.git https://github.com/u/mi-app/; do
  git -C "$T/carpeta" config remote.origin.url "$url"
  expect "nombre desde $url" "mi-app|$T/carpeta" "$(detect "$T/carpeta")"
done
git -C "$T/carpeta" -c user.email=t@t -c user.name=t commit -qm base --allow-empty
git -C "$T/carpeta" worktree add -q "$T/wt" -b otra
expect "worktree" "mi-app|$T/wt" "$(detect "$T/wt")"
exit $FAIL
