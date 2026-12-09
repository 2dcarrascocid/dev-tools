#!/usr/bin/env bash
# Prueba de setup/check-update.sh (chequeo y auto-actualización) con remotos locales.
# Uso: bash tests/update/test-check-update.sh
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
G() { git -c user.email=t@t -c user.name=t "$@"; }
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL $1"; }

mkseed() {  # $1=dir ; deja tags v1.0.0 y los de $2...
  git init -q -b main "$1/seed"; ( cd "$1/seed"
    mkdir setup; cp "$ROOT"/setup/{update.sh,lib-version.sh,lib-adf.sh,check-update.sh} setup/
    printf '#!/usr/bin/env bash\necho LINKED\n' > setup/link.sh
    printf '#!/usr/bin/env bash\n[ -n "${ADF_TEST_FAIL:-}" ] && exit 1\nexit 0\n' > setup/check-adf.sh
    echo 1.0.0 > VERSION; printf '# Changelog\n' > CHANGELOG.md
    G add -A; G commit -qm base; G tag v1.0.0
    git init -q --bare "$1/remote.git"; G push -q "$1/remote.git" HEAD:main --tags )
}
newtag() {  # $1=dir $2=versión
  ( cd "$1/seed"; echo "$2" > VERSION; G commit -qam "v$2"; G tag "v$2"; G push -q "$1/remote.git" HEAD:main --tags )
}
mkproj() {  # $1=dir ; proyecto con el toolkit en v1.0.0 (detached)
  mkdir -p "$1/proj/tools"; git clone -q "$1/remote.git" "$1/proj/tools/dev-toolkit"
  git -C "$1/proj/tools/dev-toolkit" checkout -q --detach v1.0.0
}
ver() { tr -d '[:space:]' < "$1/proj/tools/dev-toolkit/VERSION"; }
run() { ( cd "$1/proj" && ADF_HOME="$1/state" bash tools/dev-toolkit/setup/check-update.sh "${@:2}" 2>&1 ); }

# 1) PATCH: --auto actualiza y deja el caché
A="$W/a"; mkdir -p "$A"; mkseed "$A"; newtag "$A" 1.0.1; mkproj "$A"
out="$(run "$A" --auto)"
[ "$(ver "$A")" = 1.0.1 ] && echo "$out" | grep -q 'actualizado a v1.0.1' && ok "PATCH se aplica solo" || bad "PATCH se aplica solo ($out)"
grep -q '"applied":"v1.0.1"' "$A/state/update-check.json" && ok "el caché registra lo aplicado" || bad "el caché registra lo aplicado"

# 2) caché: sin remoto, dentro del TTL no consulta ni falla
mv "$A/remote.git" "$A/remote.off"
out="$(run "$A" --auto)"; rc=$?
[ $rc -eq 0 ] && [ -z "$out" ] && ok "dentro del TTL no consulta el remoto" || bad "dentro del TTL no consulta el remoto ($out)"
out="$(run "$A" --auto --force-check)"; rc=$?
[ $rc -eq 0 ] && grep -q '"ok":false' "$A/state/update-check.json" && ok "sin red: no falla y lo registra" || bad "sin red: no falla ($out)"
mv "$A/remote.off" "$A/remote.git"

# 3) MAJOR: solo avisa
B="$W/b"; mkdir -p "$B"; mkseed "$B"; newtag "$B" 2.0.0; mkproj "$B"
out="$(run "$B" --auto)"
[ "$(ver "$B")" = 1.0.0 ] && echo "$out" | grep -q 'MAJOR' && ok "MAJOR solo avisa" || bad "MAJOR solo avisa ($out)"

# 4) check-adf falla tras actualizar → rollback
C="$W/c"; mkdir -p "$C"; mkseed "$C"; newtag "$C" 1.1.0; mkproj "$C"
out="$(ADF_TEST_FAIL=1 run "$C" --auto)"
[ "$(ver "$C")" = 1.0.0 ] && echo "$out" | grep -q 'falló check-adf' && grep -q '"applied":"rollback"' "$C/state/update-check.json" && ok "rollback si check-adf falla" || bad "rollback si check-adf falla ($out)"

# 4b) la versión revertida no se reintenta en la sesión siguiente; --force-check sí
n="$(grep -c '^== ' "$C/state/update.log")"
out="$(ADF_TEST_FAIL=1 run "$C" --auto)"
[ "$(grep -c '^== ' "$C/state/update.log")" = "$n" ] && echo "$out" | grep -q 'no se reintenta' && grep -q '"applied":"rollback"' "$C/state/update-check.json" && ok "tras un rollback no reintenta" || bad "tras un rollback no reintenta ($out)"
out="$(run "$C" --auto --force-check)"
[ "$(ver "$C")" = 1.1.0 ] && ok "--force-check reintenta" || bad "--force-check reintenta ($out)"

# 5) toolkit en una rama (sigue main): no se toca
D="$W/d"; mkdir -p "$D"; mkseed "$D"; newtag "$D" 1.0.1; mkproj "$D"
git -C "$D/proj/tools/dev-toolkit" checkout -q -B main v1.0.0
out="$(run "$D" --auto)"
[ "$(ver "$D")" != 1.0.1 ] && echo "$out" | grep -q 'sigue una rama' && ok "toolkit en rama no se actualiza solo" || bad "toolkit en rama no se actualiza solo ($out)"

# 6) sin --auto solo informa; --quiet no imprime
E="$W/e"; mkdir -p "$E"; mkseed "$E"; newtag "$E" 1.0.1; mkproj "$E"
out="$(run "$E")"
[ "$(ver "$E")" = 1.0.0 ] && echo "$out" | grep -q 'hay v1.0.1' && ok "sin --auto solo informa" || bad "sin --auto solo informa ($out)"
out="$(run "$E" --quiet)"; [ -z "$out" ] && ok "--quiet no imprime" || bad "--quiet no imprime"

# 7) al día: silencio
F="$W/f"; mkdir -p "$F"; mkseed "$F"; mkproj "$F"
out="$(run "$F" --auto)"; [ -z "$out" ] && ok "al día: sin salida" || bad "al día: sin salida ($out)"

echo; echo "$PASS ok, $FAIL fallos"; [ "$FAIL" -eq 0 ]
