#!/usr/bin/env bash
# Prueba de setup/update.sh contra un remoto local (no toca el remoto real).
# Uso: bash tests/update/test-update.sh
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
G() { git -c user.email=t@t -c user.name=t "$@"; }
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL $1"; }
ver() { tr -d '[:space:]' < "$P/tools/dev-toolkit/VERSION"; }

# Remoto con setup/ mínimo (link.sh es un stub) y 3 tags.
git init -q --bare "$W/remote.git"
git init -q -b main "$W/seed"; cd "$W/seed"
mkdir setup docs; cp "$ROOT/setup/update.sh" "$ROOT/setup/lib-version.sh" "$ROOT/setup/lib-adf.sh" setup/
printf '#!/usr/bin/env bash\necho LINKED\n' > setup/link.sh
echo 1.0.0-rc.1 > VERSION; printf '# Changelog\n' > CHANGELOG.md
G add -A; G commit -qm base; G push -q "$W/remote.git" HEAD:main
echo 1.0.0 > VERSION; G commit -qam v100; G tag v1.0.0
echo 1.1.0 > VERSION; printf '## [1.1.0]\n- cosa nueva\n' >> CHANGELOG.md; G commit -qam v110; G tag v1.1.0
echo 2.0.0 > VERSION; G commit -qam v200; G tag v2.0.0
G tag v3.0.0-rc.1
G push -q "$W/remote.git" --tags

P="$W/proj"; mkdir -p "$P/tools"; git clone -q "$W/remote.git" "$P/tools/dev-toolkit"
cd "$P"; U=tools/dev-toolkit/setup/update.sh
git -C tools/dev-toolkit checkout -q --detach v1.0.0

out="$(bash $U </dev/null 2>&1)"; rc=$?
[ $rc -ne 0 ] && echo "$out" | grep -q 'MAJOR' && [ "$(ver)" = 1.0.0 ] && ok "MAJOR sin terminal se detiene" || bad "MAJOR sin terminal se detiene"

out="$(bash $U v1.1.0 </dev/null 2>&1)"; rc=$?
[ $rc -eq 0 ] && [ "$(ver)" = 1.1.0 ] && echo "$out" | grep -q 'cosa nueva' && echo "$out" | grep -q LINKED && ok "sube a v1.1.0, muestra CHANGELOG y corre link" || bad "sube a v1.1.0"

out="$(bash $U v1.0.0 </dev/null 2>&1)"; rc=$?
[ $rc -ne 0 ] && [ "$(ver)" = 1.1.0 ] && ok "rechaza bajar sin --force" || bad "rechaza bajar sin --force"

bash $U v1.0.0 --force </dev/null >/dev/null 2>&1
[ "$(ver)" = 1.0.0 ] && ok "--force permite bajar" || bad "--force permite bajar"

out="$(bash $U --force </dev/null 2>&1)"
[ "$(ver)" = 2.0.0 ] && ok "sin args elige la última estable (ignora 3.0.0-rc.1)" || bad "sin args elige la última estable"

out="$(bash $U v9.9.9 </dev/null 2>&1)"; rc=$?
[ $rc -ne 0 ] && ok "versión inexistente falla" || bad "versión inexistente falla"

out="$(bash $U --foo 2>&1)"; rc=$?
[ $rc -eq 2 ] && ok "argumento desconocido → 2" || bad "argumento desconocido → 2"

bash $U --main </dev/null >/dev/null 2>&1
[ "$(ver)" = 1.0.0-rc.1 ] && ok "--main sigue main" || bad "--main sigue main"

echo x >> "$P/tools/dev-toolkit/VERSION"
out="$(bash $U v1.1.0 </dev/null 2>&1)"; rc=$?
[ $rc -ne 0 ] && echo "$out" | grep -q 'cambios locales' && ok "cambios locales abortan" || bad "cambios locales abortan"

echo; echo "$PASS ok, $FAIL fallos"; [ "$FAIL" -eq 0 ]
