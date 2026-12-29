---
name: azdo_wiki
description: Publica la documentación Markdown del proyecto como code wiki de Azure DevOps - valida enlaces y anclas, genera .order e índice y sube una rama propia (wiki-publicada) sin modificar las fuentes. Úsalo cuando el usuario pida "publicar la wiki", "documentación en Azure DevOps" o "validar los enlaces de los docs". Requiere azdo_core (PAT). No usar para generar manuales (app_documentation).
---

# Azure DevOps — wiki como código

Comando: `adf azdo wiki <validar|generar|publicar>`. Requiere el PAT de `azdo_core` (`adf azdo setup`) para `publicar`; `validar` y `generar` no usan la red.

| Acción | Qué hace |
|---|---|
| `validar` | Enlaces y anclas internos rotos. Los externos no se consultan. |
| `generar` | Árbol en `.adf/azdo/wiki-build/` con `.order`, índice e imágenes en `.attachments`. Imprime **qué documentos quedarían visibles**. |
| `publicar` | Igual que `generar`, más: sube la rama y registra la code wiki. **Sin `--apply` solo muestra lo que haría.** |

## Reglas
- **Antes de `--apply`, muestra al usuario la lista de documentos visibles y espera su aprobación.** La lista sale de `generar` o de `publicar` sin `--apply`.
- Solo se publica Markdown que cubra la configuración. Por defecto: `README.md` (página Inicio), `docs/*.md`, `docs/adr/**/*.md` y `standards/*.md`. Todo lo demás (código, `.env`, carpetas de agentes) queda fuera.
- Configuración propia: `.adf/azdo/wiki.json` o `--config archivo` (`nombre`, `rama`, `secciones[{titulo, fuentes[]}]`). Los patrones aceptan `*` y `**`.
- Si un documento trae algo con formato de credencial (`secrets_scanner`), se aborta sin generar ni publicar.
- Las fuentes no se modifican. La rama se reemplaza completa en cada publicación y no puede ser `main` ni `master`.
- Una wiki que ya existe y apunta a otra rama **no se repunta** sin `--repuntar`. Una wiki que no es code wiki tampoco se toca: usa otro `--nombre`.
- Es idempotente: sin cambios no hay commit. La credencial viaja por entorno a git, nunca en argumentos ni en `.git/config`.

## Permisos del PAT o de la identidad de build
Code (lectura y escritura) con *Contribute* y *Create branch* sobre la rama de la wiki, y Wiki (lectura y escritura). La primera publicación conviene hacerla con tu usuario.
