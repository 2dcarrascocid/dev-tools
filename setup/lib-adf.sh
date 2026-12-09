#!/usr/bin/env bash
# Lectura y validación de adf.yaml (se carga con `.`). Solo bash + awk + sed.
#
# Subconjunto de YAML que se acepta (a propósito, para no necesitar un parser):
#   clave: valor            # comentario
#   clave: [a, b, c]        # lista en línea
#   clave:                  # lista en bloque
#     - a
#     - b
# Sin anidación, sin anclas, sin varias líneas. Nunca va un secreto en este archivo.

ADF_PROVIDERS="claude gemini codex copilot opencode"
ADF_KEYS="adf_version proveedores perfiles"
# Perfiles disponibles: profiles/*.md del toolkit (junto a setup/).
ADF_PROFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/profiles"
adf_profiles_available() { local f; for f in "$ADF_PROFILES_DIR"/*.md; do [ -f "$f" ] && basename "$f" .md; done; }

# adf_yaml_get ARCHIVO CLAVE -> valor escalar (sin comillas ni comentario) o vacío
adf_yaml_get() {
  awk -v k="$2" '
    { sub(/\r$/, "") }
    /^[[:space:]]*#/ || /^[[:space:]]*$/ { next }
    $0 ~ "^" k "[[:space:]]*:" {
      v = $0; sub("^" k "[[:space:]]*:[[:space:]]*", "", v)
      sub(/[[:space:]]+#.*$/, "", v); sub(/[[:space:]]+$/, "", v); print v; exit
    }' "$1" 2>/dev/null | sed -e "s/^[\"']//" -e "s/[\"']\$//"
}

# adf_yaml_list ARCHIVO CLAVE -> un elemento por línea (lista en línea o en bloque)
adf_yaml_list() {
  awk -v k="$2" '
    { sub(/\r$/, "") }
    /^[[:space:]]*#/ || /^[[:space:]]*$/ { next }
    inb {
      if ($0 ~ /^[[:space:]]+-[[:space:]]*/) { v = $0; sub(/^[[:space:]]+-[[:space:]]*/, "", v); sub(/[[:space:]]+#.*$/, "", v); sub(/[[:space:]]+$/, "", v); print v; next }
      exit
    }
    $0 ~ "^" k "[[:space:]]*:" {
      v = $0; sub("^" k "[[:space:]]*:[[:space:]]*", "", v); sub(/[[:space:]]+#.*$/, "", v); sub(/[[:space:]]+$/, "", v)
      if (v == "") { inb = 1; next }
      if (v ~ /^\[.*\]$/) {
        sub(/^\[/, "", v); sub(/\]$/, "", v); n = split(v, a, ",")
        for (i = 1; i <= n; i++) { x = a[i]; gsub(/^[[:space:]]+|[[:space:]]+$/, "", x); if (x != "") print x }
        exit
      }
      print v; exit
    }' "$1" 2>/dev/null | sed -e "s/^[\"']//" -e "s/[\"']\$//"
}

# adf_yaml_validate ARCHIVO -> imprime un error por línea; código 1 si hay alguno
adf_yaml_validate() {
  local f="$1" bad=0 key v p found
  [ -f "$f" ] || { echo "no existe $f"; return 1; }
  # claves de primer nivel desconocidas (atrapa errores de tipeo)
  for key in $(sed -n 's/^\([A-Za-z_][A-Za-z0-9_]*\)[[:space:]]*:.*/\1/p' "$f"); do
    case " $ADF_KEYS " in *" $key "*) ;; *) echo "clave desconocida '$key' (válidas: $ADF_KEYS)"; bad=1 ;; esac
  done
  if grep -qP '\t' "$f" 2>/dev/null || grep -q "$(printf '\t')" "$f"; then
    echo "el archivo tiene tabuladores; usa espacios"; bad=1
  fi
  v="$(adf_yaml_get "$f" adf_version)"
  if [ -n "$v" ]; then
    case "$v" in
      stable|main) ;;
      *) printf '%s' "$v" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' \
           || { echo "adf_version '$v' inválida (usa stable, main o X.Y.Z)"; bad=1; } ;;
    esac
  fi
  if grep -Eq '^proveedores[[:space:]]*:' "$f"; then
    found=0
    for p in $(adf_yaml_list "$f" proveedores); do
      found=1
      case " $ADF_PROVIDERS " in *" $p "*) ;; *) echo "proveedor desconocido '$p' (válidos: $ADF_PROVIDERS)"; bad=1 ;; esac
    done
    [ "$found" = 1 ] || { echo "proveedores está vacío (bórralo para usar todos)"; bad=1; }
  fi
  if grep -Eq '^perfiles[[:space:]]*:' "$f"; then
    local avail; avail=" $(adf_profiles_available | tr '\n' ' ') "
    found=0
    for p in $(adf_yaml_list "$f" perfiles); do
      found=1
      case "$avail" in *" $p "*) ;; *) echo "perfil desconocido '$p' (disponibles:$avail)"; bad=1 ;; esac
    done
    [ "$found" = 1 ] || { echo "perfiles está vacío (bórralo para no declarar ninguno)"; bad=1; }
  fi
  return $bad
}

# adf_version_policy ARCHIVO -> stable | main | X.Y.Z  (stable si falta)
adf_version_policy() {
  local v; v="$(adf_yaml_get "$1" adf_version 2>/dev/null)"; echo "${v:-stable}"
}
