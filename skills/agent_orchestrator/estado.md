# Estado y comandos del humano

Leer al iniciar sesión con frentes abiertos, con raíz versionada o si hay que
anotar algo en `## Para ti`.

- **Dónde**: `.adf/ESTADO.md` en la raíz del proyecto (plantilla en
  `templates/ESTADO.md.template`; `link.sh` la copia si no existe). Si hay
  un `ESTADO.md` heredado en la raíz, usá ese.
- **Raíz versionada**: si la raíz es un repo git, al iniciar sesión recordale
  al humano hacer `git pull` de la raíz antes de leer `ESTADO.md`; si
  `ESTADO.md` cambió, al cerrar la tarea anotá en `## Para ti` el commit +
  push de la raíz (no lo hagas vos).
- **Al iniciar sesión**: leelo antes de planificar. Los frentes ⏳ y ❌ son
  el punto de partida; no re-planifiques lo que ya está ✅.
- **Al cierre de cualquier tarea** (también si queda `blocked` o
  `needs_review`): la fila del frente la escribe `evidence_logger/log.sh` a
  partir del JSON (`frente`, `etapa`, `espera`, `frentes_extra`, `para_ti`).
  ✅ solo con `task_id` de evidencia; no la edites a mano.
- **Nunca ejecutes** push, tags, merges, publicaciones ni deploys (tampoco
  los Specialists). Anotalos en `## Para ti` con comando, motivo y de qué
  dependen, y mencionalos en el reporte de cierre.
- **`./tmp`**: scripts de un solo uso, logs y salidas temporales van en
  `./tmp/` (ignorado por git), nunca en la raíz ni en carpetas de código.
  Incluilo en los `constraints` de cada delegación.
