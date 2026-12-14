#!/usr/bin/env bash
# Hook de CLI de agentes (Claude Code y Gemini CLI). Lee el JSON del evento por stdin.
#   adf-hook.sh pre-edit   antes de editar: bloquea credenciales, agents/dist/ y tools/dev-toolkit/
#   adf-hook.sh post-edit  después de editar: lint (eslint local) del archivo tocado
#   adf-hook.sh stop       al terminar: adf check (check-adf.sh --project); si falla, el agente sigue trabajando
# Contrato (documentación oficial, ver docs/hooks.md): exit 2 = bloquea y stderr es el motivo.
# Rápido y sin red. ADF_HOOKS=off lo desactiva. Nunca imprime nada por stdout.
[ "${ADF_HOOKS:-on}" = "off" ] && exit 0
HOOK_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
TOOLKIT=$(cd "$HOOK_DIR/.." && pwd -P)
EVENT=${1:-}
IN=$(cat)

field() { # clave -> primer valor string del JSON (sin jq)
  printf '%s' "$IN" | tr -d '\n\r' | sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p" | head -1 | sed 's|\\\\|/|g; s|\\/|/|g'
}

case "$EVENT" in
  pre-edit)
    f=$(field file_path); [ -n "$f" ] || f=$(field path)
    [ -n "$f" ] || exit 0
    b=$(basename "$f")
    why=""
    case "$b" in
      .env.example|.env.sample|.env.template|.env.tpl|*.example|*.sample|*.template) ;;  # .env.tpl: solo referencias op://
      .env|.env.*|*.pem|*.key|*.p12|*.pfx|*.keystore|*.jks|id_rsa*|id_ed25519*|credentials*|key.properties|google-services.json|GoogleService-Info.plist)
        why="archivo de credenciales ($b): no se edita desde un agente; hacelo vos y no lo versiones" ;;
    esac
    case "$f" in
      */agents/dist/*|agents/dist/*)
        why="agents/dist/ se genera: editá agents/shared o agents/frontmatter y corré agents/build.sh" ;;
      */tools/dev-toolkit/*|tools/dev-toolkit/*)
        why="tools/dev-toolkit/ es el toolkit instalado: no se modifica desde un proyecto (adf update lo actualiza)" ;;
    esac
    if [ -n "$why" ]; then echo "adf-hook: bloqueado. $why. (Excepcional: ADF_HOOKS=off, decisión de la persona.)" >&2; exit 2; fi
    exit 0 ;;
  post-edit)
    f=$(field file_path); [ -n "$f" ] || f=$(field path)
    [ -f "$f" ] || exit 0
    case "$f" in *.js|*.jsx|*.ts|*.tsx|*.mjs|*.cjs|*.vue) ;; *) exit 0 ;; esac
    d=$(dirname "$f")
    while [ "$d" != "/" ] && [ ! -f "$d/package.json" ]; do d=$(dirname "$d"); done
    [ -x "$d/node_modules/.bin/eslint" ] || exit 0
    out=$(cd "$d" && ./node_modules/.bin/eslint --no-warn-ignored "$f" 2>&1); rc=$?
    if [ "$rc" -eq 1 ]; then printf 'adf-hook: eslint falló en %s\n%s\n' "$f" "$(printf '%s' "$out" | head -20)" >&2; exit 2; fi
    exit 0 ;;
  stop)
    printf '%s' "$IN" | tr -d '\n\r ' | grep -q '"stop_hook_active":true' && exit 0   # ya se reintentó: no entrar en bucle
    root=$(field cwd); [ -n "$root" ] || root=${CLAUDE_PROJECT_DIR:-${GEMINI_PROJECT_DIR:-$PWD}}
    [ -d "$root" ] || exit 0
    while [ "$root" != "/" ] && [ ! -f "$root/adf.yaml" ] && [ ! -d "$root/.adf" ]; do root=$(dirname "$root"); done
    { [ -f "$root/adf.yaml" ] || [ -d "$root/.adf" ]; } || exit 0
    out=$(bash "$TOOLKIT/setup/check-adf.sh" --project "$root" 2>&1); rc=$?
    if [ "$rc" -ne 0 ]; then
      printf 'adf-hook: adf check falló; la tarea no puede darse por cerrada.\n%s\n' "$(printf '%s' "$out" | grep -E 'FAIL' | head -10)" >&2
      exit 2
    fi
    exit 0 ;;
  *) echo "adf-hook: evento desconocido '$EVENT' (pre-edit | post-edit | stop)" >&2; exit 0 ;;
esac
