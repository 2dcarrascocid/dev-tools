#!/usr/bin/env bash
# adf azdo — conexión con Azure DevOps (setup, check y scan leen; wiki escribe solo con --apply).
#   setup [--proyecto-local]  pide el PAT (entrada oculta) y lo guarda con permisos 600
#   check                     qué áreas puede leer ese PAT (códigos HTTP por área)
#   scan                      inventario del proyecto en .adf/azdo/proyecto.json (ignorado por git)
#   wiki validar|generar|publicar   wiki como código (ver skills/azdo_wiki; publicar exige --apply)
#   dashboard                       plan del dashboard del equipo; con --apply lo crea o actualiza
#   reportes / testplan             convierte reportes a JUnit/Cobertura y los vincula a un Test Plan (--apply)
# Todos aceptan --org URL y --proyecto P; salvo setup, también --dry-run (sin red, sin escribir). Nunca imprime el PAT.
# Es un comando aparte: link.sh y update.sh no lo ejecutan, porque corren sin terminal.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
TOOLKIT="$(cd "$HERE/../.." && pwd -P)"
node_run() { bash "$TOOLKIT/setup/node.sh" "$HERE/azdo.mjs" "$@"; }

cmd="${1:-help}"; [ $# -gt 0 ] && shift
case "$cmd" in
  check|scan|aviso) node_run "$cmd" "$@"; exit $? ;;
  dashboard) bash "$TOOLKIT/setup/node.sh" "$HERE/../azdo_dashboard/dashboard.mjs" "$@"; exit $? ;;
  testplan) bash "$TOOLKIT/setup/node.sh" "$HERE/../azdo_testplans/testplan.mjs" "$@"; exit $? ;;
  reportes) bash "$TOOLKIT/setup/node.sh" "$HERE/../azdo_testplans/reportes.mjs" "$@"; exit $? ;;
  wiki) bash "$TOOLKIT/setup/node.sh" "$HERE/../azdo_wiki/wiki.mjs" "$@"; exit $? ;;
  help|-h|--help)
    sed -n '2,9p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
  setup) ;;
  *) echo "adf azdo: comando desconocido '$cmd' (setup, check, scan, wiki, dashboard, reportes, testplan)" >&2; exit 2 ;;
esac

# ---- setup ----
local_env=0; passthru=()
while [ $# -gt 0 ]; do
  case "$1" in
    --proyecto-local) local_env=1; shift ;;
    --org|--proyecto|--repositorio) [ $# -ge 2 ] || { echo "adf azdo setup: $1 requiere un valor" >&2; exit 2; }
      passthru+=("$1" "$2"); shift 2 ;;
    *) echo "adf azdo setup: argumento desconocido '$1'" >&2; exit 2 ;;
  esac
done

ctx="$(node_run contexto ${passthru[@]+"${passthru[@]}"})" || exit 1
org="$(printf '%s\n' "$ctx" | sed -n 's/^org=//p')"
clave="$(printf '%s\n' "$ctx" | sed -n 's/^clave=//p')"
echo "Organización: $org"

# Sin terminal (CI, hooks, agentes) no se puede pedir el PAT de forma segura: no se intenta.
if [ ! -t 0 ] || [ ! -r /dev/tty ]; then
  echo "adf azdo setup necesita una terminal interactiva. Escríbelo tú en una terminal; el PAT no debe pasar por el chat." >&2
  exit 2
fi

if [ "$local_env" -eq 1 ]; then
  dest="$(pwd -P)/.env"
  # Solo se escribe en el .env del proyecto si git ya lo ignora (si no, podría commitearse).
  git check-ignore -q "$dest" 2>/dev/null || {
    echo "adf azdo setup: $dest no está ignorado por git (o esto no es un repo). No se guarda ahí; usa el archivo de usuario (sin --proyecto-local)." >&2
    exit 1; }
else
  dest="${ADF_HOME:-$HOME/.adf}/azdo.env"
  mkdir -p "$(dirname "$dest")"
fi

printf 'Pega el PAT de Azure DevOps (no se muestra): ' > /dev/tty
IFS= read -rs pat < /dev/tty; echo > /dev/tty
pat="$(printf '%s' "$pat" | tr -d '[:space:]"'"'"'')"
case "$pat" in ''|*[!A-Za-z0-9]*) echo "adf azdo setup: el PAT está vacío o tiene caracteres no válidos; no se guardó nada." >&2; exit 1 ;; esac
n=${#pat}
if [ "$n" -ne 84 ] && [ "$n" -ne 52 ]; then
  echo "AVISO: el PAT tiene $n caracteres (un PAT actual tiene 84; uno antiguo, 52). Puede estar mal copiado o ser de otra organización." >&2
fi

# Reemplaza solo la clave de esta organización; el resto del archivo no se toca. printf es interno: el PAT no aparece en ps.
umask 077
tmp="$(mktemp "${dest}.XXXXXX")" || exit 1
trap 'rm -f "$tmp"' EXIT
if [ -f "$dest" ]; then grep -v "^[[:space:]]*\(export[[:space:]]\+\)\{0,1\}${clave}[[:space:]]*=" "$dest" > "$tmp" || true; fi
printf '%s=%s\n' "$clave" "$pat" >> "$tmp"
mv "$tmp" "$dest"; trap - EXIT
chmod 600 "$dest" 2>/dev/null || echo "AVISO: no pude aplicar chmod 600 (¿Windows?). Protege $dest con los permisos de tu usuario." >&2
unset pat
echo "Guardado en $dest (clave $clave)."
echo "Comprobando en modo lectura..."
node_run check ${passthru[@]+"${passthru[@]}"}
