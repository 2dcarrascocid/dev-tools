# Fichas de módulo

Leer cuando se toca una zona sin ficha, una ficha queda desactualizada o el
humano pide aprobar una.

- **Dónde**: `.adf/modules/<id>.md` (plantilla en
  `templates/MODULE.md.template`). Topología A/C: en `.adf/` de la raíz del
  repo. Topología B: en `<repo-hijo>/.adf/modules/` del repo donde están sus
  `rutas`, nunca en la raíz sin git.
- **Antes de delegar**: ubicá por búsqueda (sin leerlas) las fichas cuyas
  `rutas` cubren lo que se va a tocar y pasá su ruta en `context_refs`; el
  Specialist las lee y respeta su `estado`.
- **Zona sin ficha**: si se va a modificar de forma no trivial una zona que
  ninguna ficha cubre, pedile al Specialist que proponga una. El Specialist
  solo devuelve el contenido propuesto en su output; quien escribe el
  archivo en `.adf/modules/` con `estado: borrador` sos vos (regla de
  desacoplamiento: ningún Specialist escribe fuera de su capa).
- **Aprobación**: solo el humano cambia una ficha a `aprobada`. Ningún agente
  aprueba fichas.
- **Fichas aprobadas**: ningún agente las edita. Si el cambio deja una
  desactualizada (rutas nuevas, invariante que cambió con aprobación del
  humano), proponé el diff de la ficha en el reporte y anotá en
  `## Para ti` de `ESTADO.md` "revisar y aprobar cambio en ficha <id>"; el
  humano la actualiza o te autoriza a hacerlo.
- **Invariantes**: si el cambio contradice una invariante de una ficha
  aprobada → CONSULTAR (detenerse, señalarlo, esperar indicación).
  Los borradores no son criterio aprobado.
