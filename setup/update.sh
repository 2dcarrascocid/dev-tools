#!/usr/bin/env bash
# Actualiza el dev-toolkit dentro de un proyecto que lo tiene clonado
# (no-submodule) en tools/dev-toolkit, y re-sincroniza todo con link.sh.
# Correr desde la raíz del proyecto.
#
# Uso: update.sh [vX.Y.Z] [--main] [--force]
#   (sin args)  última versión estable etiquetada (vX.Y.Z); si no hay ninguna, sigue main
#   vX.Y.Z      esa versión
#   --main      sigue main (puede traer cambios sin versionar)
#   --force     permite bajar de versión y aceptar un salto MAJOR sin preguntar
# Ver docs/versionado.md.

set -e

# Todo el cuerpo va en una función: bash lee los scripts de a trozos y el checkout
# de abajo reemplaza este mismo archivo; así se parsea completo antes de ejecutar.
main() {

# La librería se resuelve antes de cambiar de versión (el checkout reemplaza estos archivos).
LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib-version.sh"

TARGET=""; USE_MAIN=0; FORCE=0
for arg in "$@"; do
  case "$arg" in
    --main) USE_MAIN=1 ;;
    --force) FORCE=1 ;;
    v[0-9]*.[0-9]*.[0-9]*) TARGET="$arg" ;;
    *) echo "Error: argumento desconocido '$arg'. Uso: update.sh [vX.Y.Z] [--main] [--force]"; exit 2 ;;
  esac
done
if [ "$USE_MAIN" = 1 ] && [ -n "$TARGET" ]; then
  echo "Error: --main y una versión explícita son excluyentes."; exit 2
fi

if [ ! -d "tools/dev-toolkit" ]; then
  echo "Error: no se encontró tools/dev-toolkit. Corré esto desde la raíz del proyecto."
  exit 1
fi

# shellcheck source=setup/lib-version.sh
. "$LIB"
# shellcheck source=setup/lib-adf.sh
. "$(dirname "$LIB")/lib-adf.sh"

cd tools/dev-toolkit

if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
  echo "Error: tools/dev-toolkit tiene cambios locales sin commitear. Resolvelos antes de actualizar."
  exit 1
fi

git fetch --tags --prune origin >/dev/null 2>&1 || { echo "Error: no se pudo traer el remoto (git fetch)."; exit 1; }

CURRENT="$(tr -d '[:space:]' < VERSION 2>/dev/null || true)"
[ -n "$CURRENT" ] || CURRENT="0.0.0"

# adf.yaml del proyecto (estamos en tools/dev-toolkit): adf_version fija la versión
# cuando no se pidió una explícita.
if [ "$USE_MAIN" = 0 ] && [ -z "$TARGET" ] && [ -f ../../adf.yaml ]; then
  case "$(adf_version_policy ../../adf.yaml)" in
    main) USE_MAIN=1; echo "adf.yaml: adf_version = main" ;;
    stable) ;;
    *) TARGET="v$(adf_version_policy ../../adf.yaml)"; echo "adf.yaml: adf_version fija $TARGET" ;;
  esac
fi

if [ "$USE_MAIN" = 0 ] && [ -z "$TARGET" ]; then
  TARGET="$(git tag -l 'v[0-9]*.[0-9]*.[0-9]*' | latest_stable)"
  if [ -z "$TARGET" ]; then
    echo "Aviso: no hay ninguna versión estable etiquetada; se sigue main."
    USE_MAIN=1
  fi
fi

if [ "$USE_MAIN" = 1 ]; then
  REF="origin/main"
else
  git rev-parse -q --verify "refs/tags/$TARGET" >/dev/null || { echo "Error: no existe la versión $TARGET."; exit 1; }
  REF="refs/tags/$TARGET"
  NEW="${TARGET#v}"
  rel="$(cmp_ver "$NEW" "$CURRENT")"
  if [ "$rel" = 0 ]; then
    echo "Ya estás en $TARGET. Se re-sincroniza con link.sh."
  elif [ "$rel" = -1 ] && [ "$FORCE" = 0 ]; then
    echo "Error: $TARGET es anterior a la versión instalada ($CURRENT). Usá --force para bajar."
    exit 1
  fi
  if [ "${NEW%%.*}" -gt "${CURRENT%%.*}" ] 2>/dev/null; then
    echo "⚠️  Salto MAJOR ($CURRENT → $NEW): puede requerir pasos manuales. Revisá el CHANGELOG."
    if [ "$FORCE" = 0 ]; then
      if [ -t 0 ]; then
        printf "¿Continuar? [s/N] "; read -r ans
        case "$ans" in s|S|y|Y) ;; *) echo "Cancelado."; exit 1 ;; esac
      else
        echo "Sin terminal interactiva: se detiene. Usá --force para aceptar."; exit 1
      fi
    fi
  fi
fi

# Entradas nuevas del CHANGELOG entre la versión instalada y la destino.
NEWLOG="$(git diff --no-color -U0 HEAD "$REF" -- CHANGELOG.md 2>/dev/null | grep '^+' | grep -v '^+++' | sed 's/^+//' || true)"
if [ -n "$NEWLOG" ]; then
  echo "── Cambios del CHANGELOG ($CURRENT → ${TARGET:-main}) ──"
  echo "$NEWLOG"
  echo "────────────────────────────────────────────"
fi

if [ "$USE_MAIN" = 1 ]; then
  git checkout -q main 2>/dev/null || git checkout -q -b main origin/main
  git merge --ff-only -q origin/main
else
  git checkout -q --detach "$REF"
fi
echo "dev-toolkit: $CURRENT → $(tr -d '[:space:]' < VERSION 2>/dev/null || echo '?') (${TARGET:-main})"
cd - > /dev/null

bash tools/dev-toolkit/setup/link.sh

# ---------- Manuales con el formato anterior de app_documentation ----------
# No se migra solo: se avisa y se indica el comando (con vista previa).
OLD_DOCS=$(find . -maxdepth 4 -path "*/docs/manuales/*.md" -not -path "./tools/*" -not -path "*/node_modules/*" \
  -exec grep -l "^| Versión doc | Fecha | Versión/commit app | Estado |" {} + 2>/dev/null | sed 's#/docs/manuales/.*#/docs/manuales#' | sort -u)
if [ -n "$OLD_DOCS" ]; then
  echo ""
  echo "📘 Manuales en el formato anterior de app_documentation:"
  for d in $OLD_DOCS; do
    echo "   - $d"
    echo "     Ver qué cambia: bash tools/dev-toolkit/setup/node.sh tools/dev-toolkit/skills/app_documentation/tools/migrate.mjs --docs $d"
    echo "     Aplicar:        (mismo comando) --aplicar"
  done
  echo "   O pedile al agente: \"migrá los manuales al formato nuevo\"."
fi

# ---------- Dependencias de app_documentation (solo si hay manuales) ----------
AD_TOOLS="tools/dev-toolkit/skills/app_documentation/tools"
if [ -f "$AD_TOOLS/package-lock.json" ] && \
   [ -n "$(find . -maxdepth 4 -path '*/docs/manuales' -type d -not -path './tools/*' -not -path '*/node_modules/*' 2>/dev/null | head -1)" ]; then
  . tools/dev-toolkit/setup/node.sh
  adf_node_require 18 "app_documentation (Word y hook pre-push)" || return 1
  if [ ! -d "$AD_TOOLS/node_modules" ] || [ "$AD_TOOLS/package-lock.json" -nt "$AD_TOOLS/node_modules/.package-lock.json" ]; then
    echo "📦 Instalando dependencias de app_documentation…"
    npm ci --prefix "$AD_TOOLS" --no-audit --no-fund >/dev/null && echo "   listo." \
      || echo "⚠️  Falló npm ci en $AD_TOOLS (reintentá a mano)."
  fi
fi
}
main "$@"
exit $?
