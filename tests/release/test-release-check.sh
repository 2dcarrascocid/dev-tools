#!/usr/bin/env bash
# release-check.sh: precondiciones de release sobre un clon temporal (sin red).
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
W="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$W"' EXIT
PASS=0; FAIL=0
ok(){ PASS=$((PASS+1)); echo "  ok   $1"; }; bad(){ FAIL=$((FAIL+1)); echo "  FAIL $1"; }
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
C="$W/c"; mkdir -p "$C"
( cd "$ROOT" && git ls-files -z --cached --others --exclude-standard | xargs -0 -I{} cp --parents {} "$C" 2>/dev/null ) || \
  ( cd "$ROOT" && tar -cf - $(git ls-files --cached --others --exclude-standard) | tar -xf - -C "$C" )
cd "$C" || exit 1
git init -q -b main . && git add -A && git commit -qm base
rc(){ bash setup/release-check.sh "$@" 2>&1; }

out="$(rc 9.9.9 --offline)"; [ $? -eq 1 ] && echo "$out" | grep -q 'VERSION no es 9.9.9' && ok "VERSION distinta → falla" || bad "VERSION"
out="$(rc abc)"; [ $? -eq 2 ] && ok "versión mal formada → error de uso" || bad "formato"

printf '9.9.9\n' > VERSION
python3 - <<'PY'
s=open('CHANGELOG.md').read()
import re
s=re.sub(r'(## \[Sin publicar\]\n)',r'\1\n',s,1)
s=s.replace('## [1.0.0]','## [9.9.9] - 2026-12-09\n\n- prueba\n\n## [1.0.0]',1)
open('CHANGELOG.md','w').write(s)
PY
out="$(rc 9.9.9 --offline)"; echo "$out" | grep -q 'CHANGELOG tiene la sección \[9.9.9\]' && ok "detecta la sección del CHANGELOG" || bad "sección ($out)"
echo "$out" | grep -q 'árbol limpio' && bad "árbol con cambios debería fallar" || ok "árbol sucio → falla"
git add -A && git commit -qm rel
out="$(rc 9.9.9 --offline)"; echo "$out" | grep -q 'Sin publicar. aún tiene contenido' && ok "«Sin publicar» con contenido → falla" || { echo "$out" | grep -q 'Sin publicar. está vacía' && ok "«Sin publicar» vacía → ok" || bad "sin publicar"; }
git tag v9.9.9
out="$(rc 9.9.9 --offline)"; echo "$out" | grep -q 'ya existe localmente' && ok "tag existente → falla" || bad "tag"
git tag -d v9.9.9 >/dev/null
git checkout -q -b otra; out="$(rc 9.9.9 --offline)"; echo "$out" | grep -q 'no en main' && ok "fuera de main → falla" || bad "rama"
echo; echo "$PASS ok, $FAIL fallos"; [ "$FAIL" -eq 0 ]
