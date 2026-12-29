# Azure DevOps en el dev-toolkit

`adf azdo` conecta el proyecto con Azure DevOps (wiki, dashboard, Test Plans) sin tocar el código del proyecto. Está escrito en Node (sin dependencias) y orquestado por bash; funciona igual para cualquier lenguaje del proyecto.

## Reglas de seguridad
- El PAT vive en `AZURE_DEVOPS_EXT_PAT` (entorno, `.env` ignorado por git o `~/.adf/azdo.env` con permisos 600) o en `System.AccessToken` dentro de un pipeline. Para varias organizaciones: `AZURE_DEVOPS_EXT_PAT_<ORG>`.
- Nunca se imprime, no se commitea y no debe pasar por el chat. Si lo pegaste en un chat, revócalo y crea otro.
- Todo es de solo lectura por defecto. Escribir en Azure DevOps exige `--apply`. `--dry-run` nunca escribe.
- Solo se habla con `https://dev.azure.com/<org>` y no se siguen redirecciones.
- Los resultados locales quedan en `.adf/azdo/`, excluido vía `.git/info/exclude` (no se modifica el `.gitignore` del proyecto).

## Primeros pasos
1. `adf azdo setup`: pide el PAT con entrada oculta, en una terminal real. Con `--proyecto-local` lo guarda en el `.env` del proyecto, solo si git ya lo ignora. `link.sh` y `update.sh` no lo piden (corren sin terminal); solo avisan si falta.
2. `adf azdo check`: qué áreas puede leer el PAT (proyecto, código, wiki, builds, Test Plans, dashboards, work items, artefactos).
3. `adf azdo scan`: inventario del proyecto en `.adf/azdo/proyecto.json`.

## Funciones
- `adf azdo wiki validar|generar|publicar`: README, `docs/`, ADR y `standards/` como wiki de código. Publicar exige `--apply`, no cambia de wiki sin `--repuntar` y revisa secretos antes. Ver `skills/azdo_wiki/SKILL.md`.
- `adf azdo dashboard`: dashboard «Entrega» (último build, historial, tendencia de pruebas, burndown, Test Plan). Solo actualiza dashboards con la marca `[dev-toolkit]`. Ver `skills/azdo_dashboard/SKILL.md`.
- `adf azdo reportes`: convierte reportes de Flutter y lcov a JUnit y Cobertura.
- `adf azdo testplan`: lee un JUnit y registra los resultados en un Test Plan; el vínculo es `[TC<id>]` en el nombre de la prueba. Ver `skills/azdo_testplans/SKILL.md`.

## Qué no incluye todavía
Pipeline (`azure-pipelines.yml`) y boards/sprints: se agregarán cuando se pidan. Los `--apply` de wiki, dashboard y Test Plans se probaron solo contra una API simulada; pruébalos primero en un proyecto de ensayo.
