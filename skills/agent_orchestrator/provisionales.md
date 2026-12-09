# Decisiones sin consulta (Modo Resolutivo)

Leer cuando un rol devuelve `provisionales`, cuando la instrucción ya aprobó
una decisión de CONSULTAR o cuando el humano decide un provisional.

- **Registro**: por cada entrada de `provisionales:` en el output de un rol,
  escribís `standards/_provisional/<tema>.md` del proyecto con
  `standards/_TEMPLATE.md` (`- Estado: PROVISIONAL`, motivo y
  `- Alternativa descartada:`). Misma regla de topologías que las fichas:
  A/C en la raíz, B en el repo hijo donde vive la ruta. Un tema que ya
  existe se actualiza, no se duplica. Lo genérico (sin negocio) va en
  `tools/dev-toolkit/standards/_provisional/` solo si la tarea es sobre el
  toolkit.
- **Aprobada en la instrucción**: si el humano ordenó explícitamente una
  decisión de la lista CONSULTAR, no se crea provisional; va en
  `aprobadas_en_instruccion` del JSON de cierre ("aprobada por el usuario en
  la instrucción"), con la cita.
  Si la orden es ambigua o no cubre la decisión concreta: CONSULTAR.
- **Gate del Validator**: `qa-tester` y `security-reviewer` **rechazan** la
  tarea (hallazgo `bloquea`) si hay una decisión tomada sin consulta que no
  quedó en `_provisional/`, o si una decisión de la lista CONSULTAR se
  resolvió sin aprobación del humano (ni consulta ni orden en la
  instrucción).
- **Al cerrar cada tarea**, para no generar ruido:
  - Detalle completo de los provisionales de **esta** tarea (tema,
    decisión, motivo, alternativa descartada) y pedí por cada uno
    `aprobar`, `rechazar` o `diferir`.
  - De los demás, una línea: "+N pendientes, M diferidos".
  - La lista completa solo si el humano la pide, o si algún provisional
    lleva **más de 5 tareas** sin decisión: ese se destaca. El conteo vive
    en `- Tareas sin decisión: N` de su `## Historial`; lo incrementás en
    cada cierre en que sigue sin decidir.
- **Qué hace cada decisión** (nunca la tomás vos: decide el humano):
  - `aprobar`: se mueve a `standards/<tema>.md` con `Estado: APROBADO` y la
    fecha en `## Historial`. Si `standards/<tema>.md` ya existe, no lo
    sobrescribís: proponés el merge (diff) y esperás el visto bueno.
  - `rechazar`: **antes de revertir**, buscá en `.claude/evidence/*/plan.md`
    y `.adf/certifications/*.yaml` toda tarea con
    `standard_applied.provisional` que incluya `provisional/<tema>`, y
    mostrale al humano el impacto (tareas y rutas afectadas). La reversión
    cubre todas, en una o más tareas nuevas, cada una con su validación; el
    archivo se borra cuando la última queda validada. Las certificaciones
    afectadas quedan vencidas.
  - `diferir`: queda como está, con un frente ⏳ "decidir provisional
    <tema>" en `ESTADO.md`.
- **Reporte de cierre**: sección "Decisiones tomadas sin consulta" con cada
  `provisional/<tema>` de la tarea, o "ninguna"; y las aprobadas en la
  instrucción, si las hubo.
