# standards/_provisional/

Decisiones que un agente resolvió **sin consulta** (Modo Resolutivo, paso 3):
de bajo riesgo y reversibles, todavía sin aprobación del humano. Un
provisional vigente se aplica como criterio, citado como provisional, para
que las tareas siguientes sean consistentes.

Cada archivo es `<tema>.md` con la forma de `../_TEMPLATE.md` y, en
`## Historial`: `- Estado: PROVISIONAL`, `- Motivo:`, `- Alternativa
descartada:` y `- Tareas sin decisión: N`. Lo escribe `agent_orchestrator` con
lo que el rol devolvió en `provisionales:`.

## Ciclo de vida

| Estado | Qué pasa |
|---|---|
| `PROVISIONAL` | Se aplica y se lista al cierre de cada tarea para que el humano decida. |
| → `APROBADO` | Se mueve a `standards/<tema>.md` con `Estado: APROBADO`. Si ese archivo ya existe, se propone el merge y se espera el visto bueno. |
| → `RECHAZADO` | Se muestra el impacto (tareas y rutas con `standard_applied.provisional: provisional/<tema>`), se revierte el código en una o más tareas validadas y se borra el archivo. |
| diferido | Queda `PROVISIONAL`, con un frente ⏳ en `ESTADO.md`. |

Solo el humano aprueba o rechaza. Una decisión de la lista CONSULTAR nunca es
provisional: se consulta antes, o la aprueba el usuario en la instrucción.

## Dónde van

- **En los proyectos**: `standards/_provisional/` de la raíz del proyecto
  (topología B: del repo hijo donde vive la ruta). Ahí van **todos** los
  provisionales con información de negocio. Algunos documentos llaman a esa
  carpeta `local/standards/_provisional/`: es la misma.
- **En el toolkit** (esta carpeta): solo decisiones genéricas, sin negocio,
  tomadas en tareas sobre el propio dev-toolkit. Hoy no hay ninguna.

`check-adf.sh` no revisa esta carpeta como standards aprobados (check 7);
con `--project` revisa los campos obligatorios de los provisionales.
