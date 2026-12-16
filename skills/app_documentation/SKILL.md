---
name: app_documentation
description: Crea, actualiza o audita la documentación de una aplicación — manuales de usuario por perfil, manual de administrador y manual de TI — en Markdown versionado y exportada a Word (.docx) con la marca del sitio (fuentes, colores, logo), encabezados, paginación, control de versiones y capturas de pantalla. Úsala cuando el usuario pida manuales o documentación de la app, y en toda tarea que agregue, cambie o elimine una funcionalidad, un perfil, un parámetro, una variable de entorno o un paso de despliegue, para actualizar los manuales en la misma tarea. No usar para documentación técnica del código (README, comentarios, ADRs).
---

# app_documentation

Mantenés 3 tipos de manual vivos por aplicación, en el repo del proyecto,
bajo `docs/manuales/`. El **Markdown es la fuente**: lo editás vos. El
**Word se genera**: nunca lo edites a mano.

Rutas de esta skill dentro de un proyecto:
`tools/dev-toolkit/skills/app_documentation/` (en adelante `$AD`).
Plantillas en `$AD/templates/`, herramientas en `$AD/tools/` (Node ≥ 18;
dependencias con `bash tools/dev-toolkit/setup/node.sh --npm ci --prefix $AD/tools`).

## Estructura en el proyecto
```
docs/manuales/
├── manuales.config.json       # marca, capturas y reglas del push
├── usuario/<perfil>.md        # un manual por perfil (ej. operador.md)
├── administrador.md
├── ti.md
├── matriz_trazabilidad.md     # funcionalidad → perfiles → secciones → capturas (interna, sin versión)
├── CHANGELOG_DOCS.md          # una fila por cambio; alimenta el "Control de versiones" del Word
├── img/
│   ├── marca/                 # logo (PNG; si es SVG, con su PNG de respaldo) y fuentes TTF
│   ├── <perfil>/*.png         # capturas de los manuales de usuario
│   ├── admin/*.png            # capturas del manual de administrador
│   └── ti/                    # diagramas (PNG + fuente .mmd al lado)
└── word/                      # GENERADO: manual-usuario-<perfil>.docx, manual-administrador.docx, manual-ti.docx
```
Con repos hijos que tienen `.git` propio, `docs/manuales/` va en el repo de la
aplicación documentada. Si no es obvio cuál, es **CONSULTAR**.

## Fuentes de verdad (en este orden)
1. El código y la configuración reales: rutas, pantallas, roles/permisos,
   variables de entorno, scripts.
2. `PROJECT.md` y `standards/` del proyecto.
3. Lo que diga el humano.

Nunca documentes algo que no puedas verificar en el código: marcalo
`> ⚠️ PENDIENTE DE VERIFICAR: <qué falta>` y reportalo. Lo que **no está en
el código por naturaleza** — RTO/RPO, contactos o roles responsables,
fecha de la última restauración probada, clasificación del documento — nace
siempre como PENDIENTE y se resuelve por **CONSULTAR**: no lo inventes ni lo
dejes como provisional.

## Encabezado de cada manual (frontmatter)
```yaml
---
documento: Manual de usuario — Operador
version: 1.0
fecha: AAAA-MM-DD
version_app: <commit corto>
estado: borrador | vigente
perfil: operador        # solo en manuales de usuario
---
```
- **Versión**: cambio menor → `x.y+1`; funcionalidad nueva o eliminada →
  `x+1.0`. Usá el versionador, que actualiza versión, fecha, commit y agrega
  la fila en `CHANGELOG_DOCS.md`:
  `bash tools/dev-toolkit/setup/node.sh $AD/tools/sync.mjs bump <usuario/operador.md> menor|mayor --seccion "<sección>" --cambio "<qué cambió>"`
- **Estado**: todo manual nace `borrador`. Pasa a `vigente` solo cuando no
  quedan PENDIENTE ni secciones sin completar y el humano lo aprueba:
  `bash tools/dev-toolkit/setup/node.sh $AD/tools/sync.mjs publicar <doc.md>` (se niega si quedan pendientes).

## Contenido obligatorio
Usá las plantillas de `$AD/templates/`. Cada sección sigue un solo modo de
Diátaxis (tutorial, guía práctica, referencia o explicación); no mezcles.

1. **Usuario (por perfil)** — el más importante, **con capturas**: qué puede
   hacer el perfil, primeros pasos (tutorial), una guía práctica por tarea
   (objetivo → requisitos → pasos numerados → resultado esperado → errores
   frecuentes) y glosario. Cada tarea lleva al menos una captura de la
   pantalla donde ocurre, con el control a usar resaltado.
2. **Administrador** — **con capturas** de las pantallas de gestión: puesta en
   marcha (tutorial), usuarios y perfiles, configuración funcional (guías),
   tabla de parámetros (nombre · descripción · valores permitidos · valor
   por defecto · efecto) y tareas periódicas.
3. **TI** — **sin capturas** (solo el diagrama de arquitectura como imagen en
   `img/ti/`, con su fuente Mermaid `.mmd` al lado): arquitectura,
   requisitos, instalación por ambiente, variables de entorno (solo nombre,
   descripción, obligatoria y ambientes; **nunca valores**), despliegue,
   monitoreo y logs, mantenimiento y continuidad operativa (respaldo y
   restauración, RTO/RPO, runbook por incidente: síntoma → diagnóstico →
   acción → verificación → escalamiento, y roles responsables).

Una imagen en Markdown — `![Pie de figura](../img/operador/registrar.png)` en
un párrafo propio — sale en el Word centrada, ajustada al ancho y como
"Figura N. Pie de figura". Si falta el archivo, el Word muestra un recuadro
"Captura pendiente" y el generador lo avisa.

## Word con la marca del sitio
`build-docx.mjs` arma cada `.docx` con: portada (logo, organización, título,
aplicación, versión, fecha, estado, clasificación), ficha del documento,
**control de versiones** (filas de `CHANGELOG_DOCS.md` de ese documento),
índice, encabezado con logo y título en todas las páginas, pie con
`<app> · v<versión> · <estado>` y **"Página X de Y"**, títulos y tablas con
las fuentes y colores de la marca.

La marca se toma **del sitio**, no se inventa:
1. `bash tools/dev-toolkit/setup/node.sh $AD/tools/detect-brand.mjs --root <repo de la app> --copiar-logo`
   propone fuentes (CSS `font-family`, Google Fonts, `next/font`, Tailwind,
   Flutter), colores (`--color-primary`…), logo y nombre, con el
   archivo:línea de origen de cada dato, y copia el logo a `img/marca/`
   (si es SVG, genera el PNG de respaldo que Word necesita).
2. Mostrale la propuesta al humano (**CONSULTAR**) y, con su confirmación,
   completá `marca` en `manuales.config.json`.
3. Word usa la fuente solo si está instalada en el equipo que abre el
   archivo. Para que viaje con el documento, agregá el `.ttf`/`.otf` en
   `img/marca/fuentes/` y en `marca.archivos_fuente` (se incrusta). Si la
   licencia de la fuente no permite incrustarla, es CONSULTAR.

Generar a mano: `bash tools/dev-toolkit/setup/node.sh $AD/tools/build-docx.mjs` (desde el repo; `--strict`
falla si quedan pendientes o capturas faltantes).

## Capturas de pantalla
`capture.mjs` (Playwright, usa Chrome o Edge instalados) recorre
`capturas.pantallas` de `manuales.config.json`:
- `id` → se guarda en `img/<id>.png` (ej. `operador/registrar`).
- `perfil` → inicia sesión con ese perfil (credenciales **solo** en variables
  de entorno `usuario_env` / `clave_env`; nunca en archivos). `null` = sin sesión.
- `url`, `esperar` (selector), `antes` (clics previos), `resaltar`
  (selectores con borde rojo), `elemento` (recortar a un elemento),
  `pagina_completa`, `fuentes` (globs del código de esa pantalla).
- `ocultar` (global y por pantalla): selectores que se tapan en gris. Todo
  dato personal visible (nombres, correos, RUT, montos reales) va acá.

La app debe estar corriendo con **datos de prueba**, nunca producción con
datos reales, y su URL en `DOCS_APP_URL`. Cada pantalla nueva que agregues a
un manual va también en `capturas.pantallas` y en la columna Capturas de la
matriz. Capturar todo: `bash tools/dev-toolkit/setup/node.sh $AD/tools/sync.mjs build --todas-las-capturas`.

## Regla de documentación viva (obligatoria)
Toda tarea que agregue, cambie o elimine una funcionalidad, un perfil, un
parámetro, una variable de entorno, una pantalla o un paso de despliegue:
1. Buscá en `matriz_trazabilidad.md` qué manuales, secciones y capturas
   afecta (si es nueva, agregá la fila).
2. Actualizá esas secciones y las pantallas en `capturas.pantallas` en la
   misma tarea, y corré el versionador (`bump`) por cada manual modificado.
3. Si la tarea no afecta ningún manual, registralo con `evidence_logger` y
   en el mensaje del commit: `Documentación: sin impacto (motivo: …)`.

La tarea no se cierra sin uno de esos dos resultados.

## Al hacer push (automático)
Instalá una vez el hook en el repo de los manuales:
`bash $AD/tools/install-hook.sh <repo>` (instala las dependencias; no pisa
un `pre-push` existente; con husky/lefthook indica la línea a agregar).

En cada `git push`, el hook (`sync.mjs pre-push`):
1. **Bloquea** si hay código cambiado sin ningún `.md` de `docs/manuales/`
   ni "Documentación: sin impacto" en los commits (`push.ignorar` define qué
   no cuenta como código).
2. **Bloquea** si un manual cambió sin subir `version` o sin su fila en
   `CHANGELOG_DOCS.md`, o si está `vigente` con pendientes.
3. **Bloquea** si `secrets_scanner` encuentra credenciales en los `.md`/`.json`
   cambiados (revisión parcial: detecta formatos de credencial conocidos, no
   valores sueltos en tablas; la revisión de contenido sigue siendo tuya).
4. **Regenera** las capturas de las pantallas cuyo código cambió (si
   `DOCS_APP_URL` está definida; si no, avisa cuáles quedaron sin actualizar)
   y los Word si cambió algún insumo.
5. Si hubo cambios, los commitea (`docs(manuales): regenerar Word y
   capturas`, con `Docs-Sync: auto`) y **detiene el push**: hay que repetir
   el mismo `git push` para que viaje ese commit.

`push.modo: "avisar"` muestra los problemas sin bloquear. Saltarlo una vez:
`DOCS_SYNC=0 git push` (dejalo justificado en la evidencia). En CI:
`bash tools/dev-toolkit/setup/node.sh $AD/tools/sync.mjs check --base origin/main`.

Los agentes no hacen push (lo hace el humano): vos dejás al día los `.md`,
la configuración y el changelog; el hook genera los Word y las capturas.

## Seguridad
- Nunca copies a los manuales valores de secretos, tokens, contraseñas, URLs
  con credenciales ni datos personales reales: usá `<VALOR>`.
- Las capturas se toman con datos de prueba y con `ocultar` para todo dato
  personal. Revisá cada captura nueva antes de cerrar la tarea.
- Credenciales de los perfiles de captura solo en variables de entorno.

## Modos de uso
- **Inicial** (no existe `docs/manuales/`): detectá los perfiles en el
  código y la marca con `detect-brand.mjs`, y presentá ambos al humano.
  Es **CONSULTAR**: detenete y reportá la propuesta; recién con la
  confirmación copiá las plantillas, completá `manuales.config.json`, creá
  los borradores (`estado: borrador`, `version: 0.1`), definí las pantallas
  a capturar e instalá el hook.
- **Migración** (existe `docs/manuales/` pero los manuales tienen la tabla
  `| Versión doc | Fecha | Versión/commit app | Estado |` en vez de
  frontmatter, o falta `manuales.config.json`): corré
  `bash tools/dev-toolkit/setup/node.sh $AD/tools/sync.mjs migrar` (vista previa), mostrale el plan al
  humano y aplicalo con `--aplicar`. Convierte encabezados a frontmatter,
  sube la versión menor con su fila en el changelog, pasa el changelog a las
  columnas nuevas, agrega la columna Capturas a la matriz y crea la
  configuración; no toca el contenido de las secciones. Después seguí como
  en Inicial solo para lo que falta: marca (CONSULTAR), pantallas a capturar
  e instalación del hook.
- **Incremental**: aplicá la regla de documentación viva.
- **Auditoría**: compará manuales, capturas y marca con el código actual, sin
  modificar nada, y entregá una tabla:
  `documento · sección · qué dice el manual · qué hace el código (archivo:línea) · acción sugerida`.
