---
name: azdo_core
description: Conecta el proyecto con Azure DevOps en solo lectura - guarda el PAT de forma segura, comprueba qué áreas puede leer (overview, boards, pipelines, test plans, artifacts, wiki, dashboards) y deja un inventario en .adf/azdo/proyecto.json. Úsalo cuando el usuario pida "conectar con Azure DevOps", "configurar el PAT", "qué hay en el devops del proyecto" o antes de usar cualquier skill azdo_*. No escribe nada en Azure DevOps ni toca archivos del proyecto.
---

# Azure DevOps — núcleo (solo lectura)

Comando: `adf azdo <setup|check|scan>` (o `bash skills/azdo_core/azdo.sh ...`).
Node 18+ (el toolkit ya lo busca con `setup/node.sh`); el proyecto puede estar en
cualquier lenguaje, no necesita Node propio.

| Comando | Qué hace |
|---|---|
| `setup` | Pide el PAT con entrada oculta y lo guarda en `~/.adf/azdo.env` (permisos 600). Con `--proyecto-local` usa el `.env` del proyecto, solo si git ya lo ignora. Luego corre `check`. |
| `check` | Lista cada área (Project, Code, Wiki, Build, Test Management, Dashboards, Widgets, Work Items, Artifacts) con su código HTTP y qué significa. |
| `scan` | Inventario mínimo (nombres, ids, conteos) en `.adf/azdo/proyecto.json`, excluido con `.git/info/exclude`. Indica qué falta (pipeline, test plan, wiki, sprint). |

`--dry-run` nunca escribe; sin PAT tampoco usa la red. `--org` y `--proyecto` reemplazan lo detectado en `origin`.

## Reglas
- **El PAT nunca pasa por el chat.** `setup` solo corre en una terminal real; sin terminal falla y explica. Si el usuario pega un PAT en la conversación, no lo uses ni lo repitas: pídele que lo escriba en `adf azdo setup` y que lo revoque.
- No leas ni muestres `.env`, `~/.adf/azdo.env` ni variables `AZURE_DEVOPS_EXT_PAT*`.
- Orden de búsqueda de la credencial: entorno, `.env` del proyecto, archivo de usuario; en cada uno primero `AZURE_DEVOPS_EXT_PAT_<ORG>` y luego `AZURE_DEVOPS_EXT_PAT`. En pipelines, `SYSTEM_ACCESSTOKEN`.
- `setup`, `check` y `scan` solo hacen `GET`. El cliente puede escribir (`POST`/`PATCH`), pero solo lo usan skills que exigen `--apply`. Sin redirecciones (la credencial no viaja a otro host). Solo `https://dev.azure.com/<org>`.
- Esta skill no escribe en Azure DevOps. Las skills que lo hagan (`azdo_wiki`, ...) exigen `--apply` y aprobación del usuario.
- Alcances mínimos del PAT para leer: Project and Team, Code, Wiki, Build, Test Management, Dashboards y Work Items en lectura, y Packaging (Artifacts) en lectura.

## Si falla
- 302 o 401 en **todas** las áreas: PAT mal copiado (un PAT actual tiene 84 caracteres) o de otra organización.
- 401 o 403 en **una** área: falta ese alcance.
- 404: no existe en el proyecto (p. ej. aún no hay Test Plans) o el nombre no coincide.
