#!/usr/bin/env bash
# adf.yaml: parser, validación, filtro de proveedores en link.sh, versión fijada
# (update.sh y check-update.sh) y check 17 de check-adf.sh.
# Uso: bash tests/adf-yaml/test-adf-yaml.sh
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
G() { git -c user.email=t@t -c user.name=t "$@"; }
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL $1"; }
eq()  { [ "$2" = "$3" ] && ok "$1" || bad "$1 (esperado '$2', salió '$3')"; }
# shellcheck source=setup/lib-adf.sh
. "$ROOT/setup/lib-adf.sh"

# ---------- parser ----------
F="$W/a.yaml"
printf '# c\nadf_version: "1.2.3"   # fija\nproveedores: [claude, gemini]\n' > "$F"
eq "escalar sin comillas ni comentario" 1.2.3 "$(adf_yaml_get "$F" adf_version)"
eq "lista en línea" "claude gemini" "$(adf_yaml_list "$F" proveedores | tr '\n' ' ' | sed 's/ $//')"
printf 'proveedores:\n  - codex   # x\n  - opencode\nadf_version: main\n' > "$F"
eq "lista en bloque" "codex opencode" "$(adf_yaml_list "$F" proveedores | tr '\n' ' ' | sed 's/ $//')"
eq "clave tras una lista en bloque" main "$(adf_yaml_get "$F" adf_version)"
printf 'adf_version: stable\r\nproveedores: [claude]\r\n' > "$F"
eq "tolera CRLF" stable "$(adf_yaml_get "$F" adf_version)"
printf 'proveedores: [claude]\n' > "$F"
eq "política por defecto" stable "$(adf_version_policy "$F")"

# ---------- validación ----------
v() { printf '%b' "$1" > "$F"; adf_yaml_validate "$F" 2>&1; }
eq "válido" "" "$(v 'adf_version: 1.0.0\nproveedores: [claude, codex]\n')"
v 'adf_vesion: 1.0.0\n' | grep -q "clave desconocida 'adf_vesion'" && ok "clave con error de tipeo" || bad "clave con error de tipeo"
v 'adf_version: latest\n' | grep -q "inválida" && ok "versión inválida" || bad "versión inválida"
v 'proveedores: [claude, vim]\n' | grep -q "proveedor desconocido 'vim'" && ok "proveedor desconocido" || bad "proveedor desconocido"
v 'proveedores: []\n' | grep -q "vacío" && ok "proveedores vacío" || bad "proveedores vacío"
eq "perfil válido" "" "$(v 'perfiles: [flutter]\n')"
v 'perfiles: [rust]\n' | grep -q "perfil desconocido 'rust'" && ok "perfil desconocido" || bad "perfil desconocido"
v 'perfiles: []\n' | grep -q "perfiles está vacío" && ok "perfiles vacío" || bad "perfiles vacío"
v 'adf_version:\t1.0.0\n' | grep -q "tabuladores" && ok "tabuladores" || bad "tabuladores"

# ---------- link.sh filtra proveedores ----------
mkproj() {
  mkdir -p "$1/tools/dev-toolkit"
  ( cd "$ROOT" && tar cf - agents setup skills/*/SKILL.md commands templates profiles ) | ( cd "$1/tools/dev-toolkit" && tar xf - )
  ( cd "$1" && git init -q . )
}
P="$W/p1"; mkproj "$P"; printf 'proveedores: [claude]\n' > "$P/adf.yaml"
( cd "$P" && bash tools/dev-toolkit/setup/link.sh --no-gate >/dev/null 2>&1 ); rc=$?
[ $rc -eq 0 ] && [ -d "$P/.claude/agents" ] && ok "link.sh con [claude] enlaza Claude" || bad "link.sh con [claude] enlaza Claude"
[ ! -e "$P/.gemini" ] && [ ! -e "$P/.codex" ] && [ ! -e "$P/.github/agents" ] && [ ! -e "$P/.opencode" ] && ok "no crea los otros proveedores" || bad "no crea los otros proveedores"
grep -q session-start.sh "$P/.claude/settings.local.json" && ok "con claude, instala el hook" || bad "con claude, instala el hook"

P="$W/p2"; mkproj "$P"; printf 'proveedores: [gemini, codex]\n' > "$P/adf.yaml"
( cd "$P" && bash tools/dev-toolkit/setup/link.sh --no-gate >/dev/null 2>&1 )
[ -d "$P/.gemini/agents" ] && [ -d "$P/.codex/skills" ] && [ ! -e "$P/.claude" ] && ok "[gemini, codex] sin .claude" || bad "[gemini, codex] sin .claude"

P="$W/p3"; mkproj "$P"
( cd "$P" && bash tools/dev-toolkit/setup/link.sh --no-gate >/dev/null 2>&1 )
[ -d "$P/.claude" ] && [ -d "$P/.gemini" ] && [ -d "$P/.codex" ] && [ -d "$P/.github" ] && [ -d "$P/.opencode" ] && ok "sin adf.yaml enlaza los 5" || bad "sin adf.yaml enlaza los 5"

P="$W/p4"; mkproj "$P"; printf 'proveedores: [vim]\n' > "$P/adf.yaml"
out="$(cd "$P" && bash tools/dev-toolkit/setup/link.sh --no-gate 2>&1)"; rc=$?
[ $rc -ne 0 ] && [ ! -e "$P/.claude" ] && echo "$out" | grep -q 'adf.yaml inválido' && ok "adf.yaml inválido: no toca nada" || bad "adf.yaml inválido: no toca nada"

# ---------- check 17 ----------
P="$W/p1"
out="$(cd "$P" && bash tools/dev-toolkit/setup/check-adf.sh --project . 2>&1 | grep '17\.')"
echo "$out" | grep -q 'OK' && ok "check 17 OK con adf.yaml válido" || bad "check 17 OK con adf.yaml válido ($out)"
printf 'adf_version: 9.9.9\nproveedores: [claude]\n' > "$P/adf.yaml"
out="$(cd "$P" && bash tools/dev-toolkit/setup/check-adf.sh --project . 2>&1 | grep -A2 '17\.')"
echo "$out" | grep -q 'WARN' && echo "$out" | grep -q 'fija 9.9.9' && ok "check 17 avisa si la versión fija no es la instalada" || bad "check 17 avisa versión fija ($out)"
printf 'proveedores: [vim]\n' > "$P/adf.yaml"
out="$(cd "$P" && bash tools/dev-toolkit/setup/check-adf.sh --project . 2>&1 | grep '17\.')"
echo "$out" | grep -q 'FAIL' && ok "check 17 FAIL con adf.yaml inválido" || bad "check 17 FAIL con adf.yaml inválido ($out)"

# ---------- versión fijada: update.sh y check-update.sh ----------
git init -q --bare "$W/remote.git"; git init -q -b main "$W/seed"
( cd "$W/seed"; mkdir setup
  cp "$ROOT"/setup/{update.sh,lib-version.sh,lib-adf.sh,check-update.sh} setup/
  printf '#!/usr/bin/env bash\necho LINKED\n' > setup/link.sh
  printf '#!/usr/bin/env bash\nexit 0\n' > setup/check-adf.sh
  echo 1.0.0 > VERSION; printf '# Changelog\n' > CHANGELOG.md
  G add -A; G commit -qm base; G tag v1.0.0
  echo 1.0.1 > VERSION; G commit -qam a; G tag v1.0.1
  echo 1.1.0 > VERSION; G commit -qam b; G tag v1.1.0
  G push -q "$W/remote.git" HEAD:main --tags )
newp() { rm -rf "$W/proj"; mkdir -p "$W/proj/tools"; git clone -q "$W/remote.git" "$W/proj/tools/dev-toolkit"; git -C "$W/proj/tools/dev-toolkit" checkout -q --detach v1.0.0; }
pv() { tr -d '[:space:]' < "$W/proj/tools/dev-toolkit/VERSION"; }

newp; printf 'adf_version: 1.0.1\n' > "$W/proj/adf.yaml"
( cd "$W/proj" && bash tools/dev-toolkit/setup/update.sh </dev/null >/dev/null 2>&1 )
eq "update.sh respeta la versión fija" 1.0.1 "$(pv)"
( cd "$W/proj" && bash tools/dev-toolkit/setup/update.sh v1.1.0 </dev/null >/dev/null 2>&1 )
eq "una versión explícita gana sobre la fija" 1.1.0 "$(pv)"

newp; printf 'adf_version: stable\n' > "$W/proj/adf.yaml"
( cd "$W/proj" && bash tools/dev-toolkit/setup/update.sh </dev/null >/dev/null 2>&1 )
eq "stable sube a la última" 1.1.0 "$(pv)"

newp; printf 'adf_version: 1.0.0\n' > "$W/proj/adf.yaml"
out="$(cd "$W/proj" && ADF_HOME="$W/st" bash tools/dev-toolkit/setup/check-update.sh --auto 2>&1)"
eq "check-update con versión fija: no actualiza" 1.0.0 "$(pv)"
eq "check-update con versión fija: silencio" "" "$out"
printf 'adf_version: stable\n' > "$W/proj/adf.yaml"; rm -rf "$W/st"
out="$(cd "$W/proj" && ADF_HOME="$W/st" bash tools/dev-toolkit/setup/check-update.sh --auto 2>&1)"
eq "check-update con stable: actualiza" 1.1.0 "$(pv)"

echo; echo "$PASS ok, $FAIL fallos"; [ "$FAIL" -eq 0 ]
