# Catálogo de herramientas externas adoptadas

Hay dos tipos de herramientas de terceros que vas a ir sumando. Tratalas
distinto:

## Tipo A — Skills sueltas, sin instalador propio

Un `SKILL.md` (o carpeta) que alguien compartió, sin paquete ni updater. Estas
sí se **vendorean** acá:

```
skills/
├── agent_orchestrator/SKILL.md
├── evidence_logger/SKILL.md
└── <nombre-skill>/SKILL.md         <- vendoreada, va directo bajo skills/
```

Pasos:
1. Copiar la carpeta completa (con su `SKILL.md`) dentro de `skills/<nombre>/`.
2. Documentarla en la tabla de abajo.
3. Commit + push. Se propaga con `git submodule update --remote`.

## Tipo B — Herramientas con instalador y updater propio

Ejemplo: **graphify** (github.com/Graphify-Labs/graphify) — mapea el repo a
un knowledge graph consultable, para no leer archivos completos. Se instala
y actualiza con su propio comando; **no se vendorea acá**, se instala directo
en tu máquina y queda disponible en todos los proyectos:

```bash
uv tool install graphifyy
graphify install           # Claude Code (user-level, sin --project)
graphify gemini install    # Gemini CLI
```

Actualizar más adelante:
```bash
uv tool upgrade graphifyy
graphify install            # re-escribe el skill con la versión nueva
```

Estas herramientas solo se **documentan** acá (para acordarte de instalarlas
en una máquina nueva), no se copian.

## Registro

| Herramienta | Tipo | Qué hace | Fuente | Instalación |
|---|---|---|---|---|
| graphify | B (instalador propio) | Mapea el código a un grafo consultable; ahorra tokens vs. leer archivos completos | github.com/Graphify-Labs/graphify | `uv tool install graphifyy && graphify install && graphify gemini install` |
| ui-ux-pro-max | B (instalador propio) | Genera sistemas de diseño (colores, tipografía, patrones) según el tipo de producto; se auto-activa en pedidos de UI/UX | github.com/nextlevelbuilder/ui-ux-pro-max-skill | `npm install -g ui-ux-pro-max-cli && uipro init --ai claude --global && uipro init --ai gemini --global` |
| azdo_core, azdo_wiki, azdo_dashboard, azdo_testplans | A (propias del toolkit) | Wiki, dashboard y Test Plans de Azure DevOps vía `adf azdo` (Node sin dependencias, solo lectura salvo `--apply`) | `skills/azdo_*` | ya incluidas; `adf azdo setup` configura el PAT (ver `docs/azure-devops.md`) |

## Evaluados, no adoptados como plataforma

Frameworks o colecciones revisados de los que se tomaron ideas puntuales,
implementadas de forma nativa en el ADF, sin instalarlos.

### QDD Framework — Descartado (reconfirmado 2026-11-05, v2.9.10)

Fuente: github.com/trdago/qdd-framework.

- **Motivos**: escribe un bloque propio en `AGENTS.md`/`CLAUDE.md` (choca con
  los symlinks a `PROJECT.md`); relay móvil y publicación automática de
  incidentes; modo goal con autoaprobación; instalación frágil en
  Windows/Git Bash.
- **Ideas tomadas** (implementación propia):
  1. Bloque obligatorio de consulta previa en los roles (a5f772a);
     reemplazado por el Modo Resolutivo el 2026-11-18.
  2. `standards/_TEMPLATE.md` (8220254; borrado en 6c6a864 y restaurado en
     b695195 con ejemplos neutros).
  3. Certificación liviana en `.adf/certifications/` (diseñada en a5f772a,
     integrada en 9dbc64c).
  4. Estado por frente (`.adf/ESTADO.md`).
  5. Comandos para el humano (`## Para ti`: push, tags, merges, deploys).
  6. Temporales en `./tmp/`.
  7. Fichas de módulo (`.adf/modules/`, solo el humano aprueba).
  8. Findings con prueba de regresión (`.adf/findings/`).
  9. Gate veraz con adopción gradual (`adopcion: gradual|estricta`).
  10. Findings con `status` y `test_result` obligatorios; el test de
      regresión nombra el id (96cad2d). Ids `FND-NNN` correlativos por repo;
      los `F-AAAAMMDD-HHMMSS` quedan como legado.
  11. Sin medir ≠ aprobado: `not_run` en los 6 roles (6a97307); con algo en
      `not_run` la tarea queda `needs_review` y decide la persona.
  12. Conformidad de standards por escenario (`<PREFIJO>-NN`) (b695195,
      lint en ff77052).
  13. Certificación con escenarios, findings y standards genéricos/locales
      (0e72c09).
  14. `./tmp` en los roles y en `project_bootstrap` (c6de63e).
- **Descartadas a propósito**: score 0-100, blueprints, dashboard,
  keep-alive, equipo resolutor, certificaciones ISO de IA.

### ECC (affaan-m/ECC, MIT) — Evaluado 2026-11-18: no instalado

Fuente: github.com/affaan-m/ECC (commit `3f14a10`). Revisados solo:
`skills/{postgres-patterns,database-migrations,api-design,e2e-testing,react-testing,security-review,security-scan,agent-security-hardening}`,
`agents/{tdd-guide,security-reviewer}.md`, `rules/{common,typescript,react,web}`
y `manifests/install-profiles.json`.

- **Ideas adaptadas a** (redacción propia, sin copia de archivos):
  `standards/api-design.md`, `standards/db-migrations.md`,
  `standards/db-postgres.md`, `standards/testing-e2e.md`,
  `standards/frontend-react.md`, checklist OWASP y falsos positivos de
  `security-reviewer`, pirámide y TDD de `qa-tester`, y prefijos y
  falsos positivos de `secrets_scanner` (`patterns.txt`; la mayoría de los
  patrones no vienen de ECC). Segunda revisión (2026-12-06, mismo repo):
  método de evaluación de roles (`eval-harness`, `agent-eval`) → `role_eval`;
  sesgo "el mismo modelo escribe y revisa" (`ai-regression-testing`) →
  `qa-tester`; qué auditar en permisos, hooks y MCP (AgentShield) →
  `check-adf.sh` check 16, redactado desde la documentación y sin ejecutar
  AgentShield; contexto acotado y apagado por variable de entorno en hooks →
  convención del README.
- **Descartado**: `security-scan` (depende de `npx ecc-agentshield` y es solo
  Claude), hooks de runtime, `rules/common` (redundante o específico de
  Claude), cobertura mínima de 80 % (choca con el gate veraz y
  `adopcion: gradual`), paginación por offset con total (choca con
  `paginacion-cursor.md`), flujos por ORM, snippets por framework y
  contenido Web3.
- **Pospuesto**: perfiles de instalación en `link.sh` (idea de
  `install-profiles.json`).

### expo/skills — Pendiente, condicionado a stack

Fuente: github.com/expo/skills. Solo si `mobile-dev` pasa de Flutter a
Expo/React Native.

- **Ideas tomadas** (implementación propia): router con mapa por objetivo,
  descriptions con "No usar para…", "Versión antes de opinar", lint de skills
  con bloque canónico.
- **Si se instala**: solo las skills de framework, sin el bloque de feedback
  (envía contexto a Expo) ni el MCP remoto sin evaluar.

### Otras herramientas evaluadas

| Herramienta | Estado | Notas |
|---|---|---|
| ruflo (ex claude-flow) — github.com/ruvnet/ruflo | Descartado | Redundante con `agent_orchestrator` / `evidence_logger`; la federación entre máquinas es un riesgo innecesario. |
| LightRAG — github.com/HKUDS/LightRAG | No aplica | Infra de aplicación (RAG para usuarios finales), no dev-tooling. |
| n8n-mcp — github.com/czlonkowski/n8n-mcp | Pendiente | Sólido y acotado; sin caso de uso hoy. |
| Archify — github.com/tt-a1i/archify | Pendiente | Diagramas HTML interactivos, complementa graphify. Dudas: no confirma soporte de Gemini CLI; consulta updates cada ~72 h (desactivable con `ARCHIFY_UPDATE_CHECK_DISABLED=1`). Probar primero en un monorepo. |
| Ollama + Continue | Instalado (solo Mac) | Modelos locales para tareas acotadas y código que no debe salir de la máquina; complementan, no reemplazan, a los CLIs de pago. La configuración vive fuera del toolkit. |

## Riesgos de proveedor

Sin acción por ahora; se revisan al planificar cada versión.

- **Gemini CLI → Antigravity CLI** (anotado 2026-11-07): la documentación
  oficial (geminicli.com/docs/hooks) avisa que desde el 2026-06-18 los
  usuarios sin pago y de Google One pasaron a Antigravity CLI, y que Gemini
  CLI no está optimizado para los modelos nuevos. El ADF sigue generando
  `agents/dist/gemini/`; no se sabe si Antigravity lee `.gemini/` ni si
  conserva el sistema de hooks.
