#!/usr/bin/env bash
# Hook SessionStart de Claude Code (lo instala link.sh en .claude/settings.local.json).
# 1) deja el devpanel arriba; 2) revisa y aplica actualizaciones PATCH/MINOR del toolkit.
# Lo que imprime por stdout lo ve el agente al iniciar la sesión. Nunca falla.
# --quiet: hace lo mismo pero sin imprimir nada (Gemini y Copilot; su contrato de salida no se asume).
[ "${1:-}" = "--quiet" ] && exec >/dev/null 2>&1
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ "${DEVPANEL_OFF:-}" != 1 ] && [ -x "$HERE/../devpanel/bin/devpanel" ]; then
  # El aviso de Node ausente va por stdout: el panel arranca en segundo plano y no se vería.
  bash "$HERE/node.sh" --check 2>&1 && nohup bash "$HERE/../devpanel/bin/devpanel" ensure >/dev/null 2>&1 &
fi
[ "${ADF_AUTO_UPDATE:-1}" = 0 ] && exit 0
bash "$HERE/check-update.sh" --auto 2>/dev/null
exit 0
