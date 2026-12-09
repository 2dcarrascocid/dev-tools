#!/usr/bin/env bash
# Funciones de versión compartidas por update.sh y check-update.sh (se cargan con `.`).
# Solo bash 3.2+ (macOS) y utilidades POSIX.

# cmp_ver A B -> imprime -1, 0 o 1 (A frente a B). Una pre-versión (1.0.0-rc.1)
# es menor que la estable del mismo número (1.0.0).
cmp_ver() {
  local a="${1#v}" b="${2#v}" pa="" pb=""
  case "$a" in *-*) pa="${a#*-}"; a="${a%%-*}" ;; esac
  case "$b" in *-*) pb="${b#*-}"; b="${b%%-*}" ;; esac
  local a1 a2 a3 b1 b2 b3
  IFS=. read -r a1 a2 a3 <<EOV
$a
EOV
  IFS=. read -r b1 b2 b3 <<EOV
$b
EOV
  a1=${a1:-0}; a2=${a2:-0}; a3=${a3:-0}; b1=${b1:-0}; b2=${b2:-0}; b3=${b3:-0}
  if [ "$a1" -ne "$b1" ]; then [ "$a1" -lt "$b1" ] && echo -1 || echo 1; return; fi
  if [ "$a2" -ne "$b2" ]; then [ "$a2" -lt "$b2" ] && echo -1 || echo 1; return; fi
  if [ "$a3" -ne "$b3" ]; then [ "$a3" -lt "$b3" ] && echo -1 || echo 1; return; fi
  if [ -n "$pa" ] && [ -z "$pb" ]; then echo -1; return; fi
  if [ -z "$pa" ] && [ -n "$pb" ]; then echo 1; return; fi
  echo 0
}

# latest_stable: lee nombres de tag por stdin (uno por línea) e imprime el
# mayor vX.Y.Z estable (ignora pre-versiones). Vacío si no hay ninguno.
latest_stable() {
  local best="" t
  while IFS= read -r t; do
    case "$t" in v[0-9]*.[0-9]*.[0-9]*) ;; *) continue ;; esac
    printf '%s' "$t" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+$' || continue
    if [ -z "$best" ] || [ "$(cmp_ver "$t" "$best")" = 1 ]; then best="$t"; fi
  done
  printf '%s' "$best"
}

# bump_level ACTUAL NUEVA -> none | patch | minor | major
bump_level() {
  local c="${1#v}" n="${2#v}"
  c="${c%%-*}"; n="${n%%-*}"
  [ "$(cmp_ver "$2" "$1")" = 1 ] || { echo none; return; }
  local c1 c2 n1 n2
  IFS=. read -r c1 c2 _ <<EOV
$c
EOV
  IFS=. read -r n1 n2 _ <<EOV
$n
EOV
  if [ "${n1:-0}" != "${c1:-0}" ]; then echo major
  elif [ "${n2:-0}" != "${c2:-0}" ]; then echo minor
  else echo patch; fi
}
