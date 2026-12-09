#!/usr/bin/env bash
# Revisa si hay una versión estable nueva del toolkit y, con --auto, la aplica
# cuando es seguro. Pensado para correr al iniciar la sesión (ver session-start.sh).
#
# Uso: check-update.sh [--auto] [--force-check] [--quiet]
#   --auto         aplica PATCH y MINOR; MAJOR solo se avisa. No toca un toolkit que
#                  sigue una rama (main) ni uno con cambios locales. Si tras actualizar
#                  `check-adf.sh` falla, vuelve a la versión anterior.
#   --force-check  ignora el caché (por defecto se consulta el remoto 1 vez al día)
#   --quiet        no imprime nada (el resultado queda en el caché)
#
# Estado: ${ADF_HOME:-~/.adf}/update-check.json (lo lee el devpanel) y update.log.
# Solo bash + git. Si no hay red, no falla: se queda con el último resultado.
# Sale siempre con 0 (no debe romper el inicio de una sesión).

set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOLKIT="$(cd "$HERE/.." && pwd -P)"
# shellcheck source=setup/lib-version.sh
. "$HERE/lib-version.sh"
# shellcheck source=setup/lib-adf.sh
. "$HERE/lib-adf.sh"

AUTO=0; FORCE=0; QUIET=0
for a in "$@"; do
  case "$a" in
    --auto) AUTO=1 ;; --force-check) FORCE=1 ;; --quiet) QUIET=1 ;;
    *) echo "check-update: argumento desconocido '$a'" >&2; exit 0 ;;
  esac
done
say() { [ "$QUIET" = 1 ] || echo "$*"; }

STATE="${ADF_HOME:-$HOME/.adf}"; CACHE="$STATE/update-check.json"; LOG="$STATE/update.log"
FAILED="$STATE/rollbacks"   # una línea por intento revertido: epoch<TAB>versión<TAB>toolkit
TTL_OK="${ADF_UPDATE_TTL:-86400}"; TTL_FAIL=3600; TIMEOUT="${ADF_UPDATE_TIMEOUT:-4}"
mkdir -p "$STATE" 2>/dev/null || exit 0
NOW="$(date +%s)"
CURRENT="$(tr -d '[:space:]' < "$TOOLKIT/VERSION" 2>/dev/null || true)"; CURRENT="${CURRENT:-0.0.0}"

# ¿esta versión ya se revirtió en este toolkit hace menos de un TTL?
rolled_back() {
  [ -f "$FAILED" ] || return 1
  V="v$LATEST" T="$TOOLKIT" awk -F'\t' -v now="$NOW" -v ttl="$TTL_OK" \
    '$2 == ENVIRON["V"] && $3 == ENVIRON["T"] && now - $1 < ttl { f = 1 } END { exit !f }' "$FAILED"
}

jget() { sed -n "s/.*\"$1\": *\"\{0,1\}\([^\",}]*\)\"\{0,1\}.*/\1/p" "$CACHE" 2>/dev/null | head -1; }

write_cache() {  # latest ok applied
  local lvl; lvl="$(bump_level "$CURRENT" "${1:-$CURRENT}")"
  printf '{"current":"%s","latest":"%s","level":"%s","checked_at":%s,"ok":%s,"applied":"%s"}\n' \
    "$CURRENT" "${1#v}" "$lvl" "$NOW" "$2" "${3:-}" > "$CACHE.tmp" && mv "$CACHE.tmp" "$CACHE"
}

# ---- 0) adf.yaml: solo "stable" se actualiza solo; fijar X.Y.Z o main es decisión del proyecto ----
ROOT="${CLAUDE_PROJECT_DIR:-$PWD}"
SAME=0
[ -d "$ROOT/tools/dev-toolkit" ] && [ "$(cd "$ROOT/tools/dev-toolkit" && pwd -P)" = "$TOOLKIT" ] && SAME=1
if [ "$SAME" = 1 ] && [ -f "$ROOT/adf.yaml" ] && [ "$(adf_version_policy "$ROOT/adf.yaml")" != stable ]; then
  write_cache "$CURRENT" true
  exit 0
fi

# ---- 1) ¿hay que consultar el remoto? ----
fresh=0
if [ "$FORCE" = 0 ] && [ -f "$CACHE" ]; then
  at="$(jget checked_at)"; ok="$(jget ok)"; cc="$(jget current)"
  ttl="$TTL_OK"; [ "$ok" = true ] || ttl="$TTL_FAIL"
  [ -n "$at" ] && [ "$cc" = "$CURRENT" ] && [ $((NOW - at)) -lt "$ttl" ] && fresh=1
fi

if [ "$fresh" = 0 ]; then
  tmp="$(mktemp 2>/dev/null || echo "$STATE/.tags.$$")"
  GIT_TERMINAL_PROMPT=0 git -C "$TOOLKIT" ls-remote --tags --refs origin > "$tmp" 2>/dev/null &
  gpid=$!
  ( sleep "$TIMEOUT"; kill "$gpid" 2>/dev/null ) >/dev/null 2>&1 &
  wpid=$!
  wait "$gpid" 2>/dev/null; rc=$?
  kill "$wpid" 2>/dev/null; wait "$wpid" 2>/dev/null
  if [ "$rc" -eq 0 ]; then
    latest="$(sed -n 's#.*refs/tags/##p' "$tmp" | latest_stable)"
    if [ -n "$latest" ]; then write_cache "$latest" true; else write_cache "$CURRENT" true; fi
  else
    prev="$(jget latest)"; write_cache "${prev:-$CURRENT}" false
  fi
  rm -f "$tmp"
fi

LATEST="$(jget latest)"; LEVEL="$(jget level)"
[ -n "$LATEST" ] || exit 0
if [ "$LEVEL" = none ] || [ -z "$LEVEL" ]; then exit 0; fi

# ---- 2) aplicar si corresponde ----
if [ "$AUTO" = 1 ] && { [ "$LEVEL" = patch ] || [ "$LEVEL" = minor ]; }; then
  if [ "$SAME" = 0 ]; then
    say "dev-tools: hay v$LATEST (tienes $CURRENT, $LEVEL). Actualiza con: bash tools/dev-toolkit/setup/update.sh"
  elif git -C "$TOOLKIT" symbolic-ref -q HEAD >/dev/null 2>&1; then
    say "dev-tools: hay v$LATEST ($LEVEL), pero este toolkit sigue una rama; no se actualiza solo. Usa: bash tools/dev-toolkit/setup/update.sh"
  elif [ -n "$(git -C "$TOOLKIT" status --porcelain --untracked-files=no 2>/dev/null)" ]; then
    say "dev-tools: hay v$LATEST ($LEVEL), pero tools/dev-toolkit tiene cambios locales; no se actualiza solo."
  elif [ "$FORCE" = 0 ] && rolled_back; then
    write_cache "$LATEST" true "rollback"
    say "dev-tools: v$LATEST ya falló check-adf aquí; no se reintenta por ahora. Detalle en $LOG"
  else
    PREV_SHA="$(git -C "$TOOLKIT" rev-parse HEAD)"
    { echo "== $(date '+%F %T') $CURRENT -> v$LATEST ($LEVEL) en $ROOT"; } >> "$LOG"
    if ( cd "$ROOT" && bash tools/dev-toolkit/setup/update.sh "v$LATEST" </dev/null ) >> "$LOG" 2>&1; then
      if ( cd "$ROOT" && bash tools/dev-toolkit/setup/check-adf.sh --project . ) >> "$LOG" 2>&1; then
        CURRENT="$(tr -d '[:space:]' < "$TOOLKIT/VERSION")"
        write_cache "$LATEST" true "v$LATEST"
        say "dev-tools: actualizado a v$LATEST ($LEVEL). Cambios en $TOOLKIT/CHANGELOG.md"
        exit 0
      fi
      git -C "$TOOLKIT" checkout -q --detach "$PREV_SHA" >> "$LOG" 2>&1
      ( cd "$ROOT" && bash tools/dev-toolkit/setup/link.sh </dev/null ) >> "$LOG" 2>&1
      write_cache "$LATEST" true "rollback"
      printf '%s\t%s\t%s\n' "$NOW" "v$LATEST" "$TOOLKIT" >> "$FAILED"
      say "dev-tools: v$LATEST falló check-adf; se volvió a $CURRENT. Detalle en $LOG"
    else
      say "dev-tools: no se pudo actualizar a v$LATEST. Detalle en $LOG"
    fi
  fi
  exit 0
fi

if [ "$LEVEL" = major ]; then
  say "dev-tools: hay v$LATEST (MAJOR, tienes $CURRENT). Requiere confirmación: bash tools/dev-toolkit/setup/update.sh v$LATEST"
else
  say "dev-tools: hay v$LATEST (tienes $CURRENT, $LEVEL). Actualiza con: bash tools/dev-toolkit/setup/update.sh"
fi
exit 0
