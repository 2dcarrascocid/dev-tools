#!/usr/bin/env bash
# Prueba de humo: adf init → doctor → check → report sobre un proyecto de la topología dada.
#   smoke.sh <A|B|C>
ROOT=$(cd "$(dirname "$0")/../.." && pwd -P)
T=${1:?uso: smoke.sh <A|B|C>}
TMP=$(mktemp -d 2>/dev/null || mktemp -d -t adf-smoke)
trap 'rm -rf "$TMP"' EXIT
FAILS=0
step() { d=$1; shift; if "$@" >"$TMP/out" 2>&1; then echo "ok    $d"; else echo "FAIL  $d"; sed 's/^/      /' "$TMP/out" | tail -15; FAILS=$((FAILS+1)); fi; }
P="$TMP/proyecto"
bash "$ROOT/tests/fixtures/make-fixture.sh" "$T" "$P" >/dev/null || exit 1
cd "$P" || exit 1
mkdir -p tools/dev-toolkit
(cd "$ROOT" && tar cf - --exclude=.git --exclude=node_modules --exclude=tests agents setup skills commands templates profiles hooks standards bin docs VERSION 2>/dev/null) | (cd "$P/tools/dev-toolkit" && tar xf -)
ADF="bash $P/tools/dev-toolkit/bin/adf"
export MSYS=winsymlinks:nativestrict ADF_AUTO_UPDATE=0
step "[$T] adf init (crea adf.yaml y enlaza)" $ADF init
step "[$T] adf.yaml existe" test -f adf.yaml
step "[$T] roles enlazados en Claude Code" sh -c 'ls .claude/agents/base/*.md >/dev/null'
step "[$T] hook pre-commit instalado" sh -c 'for r in . */; do [ -e "$r/.git" ] && grep -q adf-gate "$r/.git/hooks/pre-commit" && exit 0; done; exit 1'
step "[$T] adf doctor" $ADF doctor
step "[$T] adf check" $ADF check
step "[$T] adf report" $ADF report
echo "$FAILS fallas"; [ "$FAILS" -eq 0 ]
