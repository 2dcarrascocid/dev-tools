#!/usr/bin/env bash
# Genera los agentes/skills finales combinando cuerpo (shared/, provider-agnostic)
# + frontmatter (frontmatter/<provider>/, específico de cada CLI).
# Correr desde la raíz del repo dev-toolkit cada vez que edites shared/ o
# frontmatter/, y commitear el resultado en dist/.

set -e
cd "$(dirname "$0")"

# Lee una clave de models.conf (ignora CR y espacios). Falla si no existe.
conf_get() {
  local v
  v=$(tr -d '\r' < models.conf | sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*//p" | sed 's/[[:space:]]*$//' | tail -1)
  if [ -z "$v" ]; then
    echo "Error: falta '$1' en agents/models.conf" >&2
    exit 1
  fi
  printf '%s' "$v"
}

# Modelo de un rol para un proveedor: nivel del rol → modelo del nivel.
model_for() {
  local tier
  tier=$(conf_get "rol.$2") || exit 1
  conf_get "$1.$tier"
}

# Frontmatter con el modelo aplicado: si ya tiene `model:`, se reemplaza el
# valor; si no lo tiene, se agrega antes del cierre salvo que sea `inherit`.
apply_model() {
  tr -d '\r' < "$1" | awk -v m="$2" '
    /^---$/ { n++; if (n == 2 && !done && m != "inherit") print "model: " m; print; next }
    n == 1 && /^model:/ { print "model: " m; done = 1; next }
    { print }'
}

# frontmatter (con modelo) + cuerpo, sin los marcadores adf:* (solo sirven en
# shared/ para que check-adf.sh valide y resincronice los bloques comunes).
# $3 = proveedor (vacío: sin modelo por rol, caso Codex).
combine() {
  local fm model
  if [ -n "$3" ]; then
    model=$(model_for "$3" "$(basename "$2" .md)") || exit 1
    fm=$(apply_model "$1" "$model")
  else
    fm=$(cat "$1")
  fi
  { printf '%s\n' "$fm"; cat "$2"; } | sed -e '/^<!-- adf:modo-resolutivo:start -->$/d' \
                                           -e '/^<!-- adf:modo-resolutivo:end -->$/d' \
                                           -e '/^<!-- adf:secretos:start -->$/d' \
                                           -e '/^<!-- adf:secretos:end -->$/d'
}

# Claude, Gemini y OpenCode: subagentes, un archivo .md por rol
for provider in claude gemini opencode; do
  mkdir -p "dist/$provider"
  for body in shared/*.md; do
    name=$(basename "$body")
    fm="frontmatter/$provider/$name"
    if [ ! -f "$fm" ]; then
      echo "Aviso: falta frontmatter/$provider/$name, se omite."
      continue
    fi
    combine "$fm" "$body" "$provider" > "dist/$provider/$name"
  done
done

# Codex: skills (SKILL.md), un directorio por rol (requisito del formato)
mkdir -p dist/codex
for body in shared/*.md; do
  name=$(basename "$body" .md)
  fm="frontmatter/codex/$name.md"
  if [ ! -f "$fm" ]; then
    echo "Aviso: falta frontmatter/codex/$name.md, se omite."
    continue
  fi
  mkdir -p "dist/codex/$name"
  combine "$fm" "shared/$name.md" > "dist/codex/$name/SKILL.md"
done

# Copilot: custom agents, la extensión .agent.md es requisito del formato
mkdir -p dist/copilot
for body in shared/*.md; do
  name=$(basename "$body" .md)
  fm="frontmatter/copilot/$name.md"
  if [ ! -f "$fm" ]; then
    echo "Aviso: falta frontmatter/copilot/$name.md, se omite."
    continue
  fi
  combine "$fm" "$body" copilot > "dist/copilot/$name.agent.md"
done

echo "Generado: agents/dist/{claude,gemini,opencode}/*.md, agents/dist/codex/*/SKILL.md, agents/dist/copilot/*.agent.md"
