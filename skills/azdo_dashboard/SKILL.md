---
name: azdo_dashboard
description: Crea o actualiza el dashboard del equipo en Azure DevOps desde una plantilla JSON - último build y artefactos, historial de build, tendencia de pruebas, burndown del sprint, gráfico de Test Plan y accesos del proyecto con próximos pasos. Úsalo cuando el usuario pida "armar el dashboard", "tablero de entrega" o "resumen del proyecto en Azure DevOps". Requiere azdo_core (PAT). No usar para métricas fuera de Azure DevOps.
---

# Azure DevOps — dashboard del equipo

Comando: `adf azdo dashboard [--apply] [--equipo NOMBRE] [--plantilla archivo] [--adoptar] [--listar-tipos]`.

- **Sin `--apply` solo muestra el plan** (qué dashboard y widgets crearía o cambiaría). Lee de Azure DevOps, no escribe.
- Con `--apply` crea el dashboard o actualiza los widgets que cambiaron. Es repetible: sin cambios no escribe.
- Versiones de API: dashboards `7.1-preview.3`, widgets `7.1-preview.2`.
- Los tipos de widget se buscan **por nombre en el catálogo de la organización** (`--listar-tipos` los muestra); nunca hay ids fijos. Un tipo que no exista se omite y se informa.

## Reglas
- **Muestra el plan al usuario y espera su aprobación antes de `--apply`.**
- Solo se modifica un dashboard que lleve la marca `[dev-toolkit]` en su descripción. Uno con el mismo nombre creado a mano **no se toca**: cambia el nombre en la plantilla, o usa `--adoptar` para actualizar solo sus widgets (la descripción no se cambia, así que hay que repetir `--adoptar`).
- Dentro de un dashboard propio, los widgets se reconocen por nombre; los que no están en la plantilla no se tocan, y lo configurado en la web (pipeline, equipo, plan) se conserva.
- Plantilla: `--plantilla`, o `.adf/azdo/dashboard.json`, o la de la skill (`dashboard.default.json`). Cada widget: `nombre`, `tipo` (nombre o lista de alternativas) o `contributionId`, `posicion [fila, columna]`, `tamano [filas, columnas]`, `settings` opcional y `nota` (qué configurar a mano).
- `generado: "resumen"` escribe el último build de la rama (estado, commit, pruebas, cobertura y artefactos). `generado: "accesos"` escribe los enlaces del proyecto; con `"pendientes": "auto"` los próximos pasos salen de lo que realmente falta (pipeline, sprint, Test Plan).
- Esos dos widgets Markdown se sobrescriben en cada corrida: lo que se edite a mano en ellos se pierde.

## Después de crearlo
Hay widgets que Azure DevOps solo configura en la web, una vez: Historial de build y Tendencia de pruebas (elegir pipeline), Burndown (equipo) y Test Plan (plan, suite y gráfico). El comando lo recuerda al terminar.

## Permisos
PAT con Team dashboards (Manage), y en lectura Build, Test Management, Code, Work Items y Project and Team.
