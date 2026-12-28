# shellcheck shell=bash
# devpanel: al abrir claude, gemini, codex u opencode se levanta el panel de agentes.
# Se carga desde ~/.bashrc o ~/.zshrc (lo agrega install.sh). Requiere DEVPANEL_HOME.
# Para desactivarlo en una terminal: export DEVPANEL_OFF=1

# Detecta el proyecto actual desde el directorio de trabajo (git root o carpeta actual)
_devpanel_detect_project() {
  local cwd="$(pwd -P)"
  local project_dir=""
  local project_name=""

  # Buscar root git hacia arriba
  local dir="$cwd"
  while [ "$dir" != "/" ] && [ -n "$dir" ]; do
    if [ -e "$dir/.git" ]; then   # en un worktree .git es un archivo
      project_dir="$dir"
      project_name="$(basename "$dir")"
      # Si hay remote origin, usar nombre del repo
      local remote_name=$(cd "$dir" && git config --get remote.origin.url 2>/dev/null | sed -e 's#/*$##' -e 's#\.git$##' -e 's#.*[:/]##')
      [ -n "$remote_name" ] && project_name="$remote_name"
      break
    fi
    dir="$(dirname "$dir")"
  done

  # Fallback: carpeta actual
  if [ -z "$project_dir" ]; then
    project_dir="$cwd"
    project_name="$(basename "$cwd")"
  fi

  echo "$project_name|$project_dir"
}

_devpanel_ensure() {
  [ -n "${DEVPANEL_OFF:-}" ] && return 0
  [ -x "${DEVPANEL_HOME:-}/bin/devpanel" ] || return 0

  # Si no hay un Node que sirva, avisar aquí: el panel arranca en segundo plano y no se vería.
  bash "$DEVPANEL_HOME/../setup/node.sh" --check || return 0

  # Detectar proyecto en tiempo de ejecución (desde el cwd actual)
  local proj_info=$(_devpanel_detect_project)
  local project_name="${proj_info%%|*}"
  local project_dir="${proj_info##*|}"

  # en segundo plano, para no demorar el arranque del CLI
  ( DEVPANEL_PROJECT="$project_name" DEVPANEL_PROJECT_DIR="$project_dir" "$DEVPANEL_HOME/bin/devpanel" ensure >/dev/null 2>&1 & )
}

claude() { _devpanel_ensure; command claude "$@"; }
gemini() { _devpanel_ensure; command gemini "$@"; }
codex()  { _devpanel_ensure; command codex  "$@"; }
opencode() { _devpanel_ensure; command opencode "$@"; }

alias devpanel='"$DEVPANEL_HOME/bin/devpanel"'
