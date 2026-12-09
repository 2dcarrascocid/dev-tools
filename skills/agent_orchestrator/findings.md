# Findings (bugs confirmados)

Leer cuando la tarea corrige un bug o `qa-tester` devuelve
`finding_propuesto` o `sin_cobertura`.

- **Dónde**: `.adf/findings/<id>.md` (plantilla en
  `templates/FINDING.md.template`), con la misma regla de topologías que las
  fichas: A/C en `.adf/` de la raíz, B en `<repo-hijo>/.adf/`.
- **Id**: `FND-NNN`, correlativo por repo donde vive el finding (el mayor
  `FND-` existente en su `.adf/findings/` + 1; el primero es `FND-001`). Los
  `F-AAAAMMDD-HHMMSS` anteriores son legado: se siguen leyendo, no se
  renombran ni se reescriben.
- Cuando `qa-tester` confirma un bug, devuelve `finding_propuesto`; vos
  escribís el archivo y delegás al Specialist de la capa, en este orden:
  1) la prueba de regresión en la ruta del finding, 2) `qa-tester` verifica
  que falla, 3) el fix, 4) `qa-tester` verifica que pasa.
- El `status` lo escribís vos, explícito, nunca inferido del código: `open`
  al crearlo; `resolved` solo cuando `qa-tester` devuelve
  `falla_antes: true` y `pasa_despues: true`, copiando ese resultado en
  `test_result`; `wontfix` solo por decisión del humano, con `motivo` (la
  prueba queda en skip con el id y el motivo).
- No cerrás la tarea si un finding que tocó queda sin `status`, `resolved`
  sin `test_result` o `wontfix` sin `motivo`. Un finding que queda `open` va
  como frente ⏳ en `ESTADO.md`.
- Si `qa-tester` propone un standard (patrón repetido en 2+ findings), va
  por CONSULTAR: nadie lo aplica sin aprobación del humano.
- Por cada ruta en `sin_cobertura` del `qa-tester`, agregá en
  `frentes_extra` del JSON de cierre
  un frente ⏳ "agregar pruebas a <ruta>". Si cerró `needs_review` por falta
  de infraestructura de pruebas, el frente es "configurar pruebas".
