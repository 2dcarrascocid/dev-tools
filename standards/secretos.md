# Secretos por contexto (1Password, referencias op:// y aislamiento)

Standard genérico del dev-toolkit. En un proyecto se lee desde
`tools/dev-toolkit/standards/secretos.md`. Si el proyecto tiene un standard
local de secretos, prevalece el local y el agente señala la diferencia.

---

## Nombre del standard
Gestión de secretos por contexto

## Cuándo aplica
Toda tarea que use, agregue o configure credenciales, variables de entorno o
archivos `.env*`.

## Criterio (obligatorio, no interpretable)
1. 1Password es la única fuente de verdad. En el repo solo hay `.devkit.yml`,
   `.env.tpl` (solo referencias `op://`) y `.env.example` (solo placeholders).
2. Un contexto (`empresa-proyecto-entorno`) tiene una bóveda. Sus referencias
   no apuntan a otra.
3. Las variables llevan prefijo de proyecto (`PROYECTO_DB_URL`, no `DB_URL`).
4. Los comandos que necesitan credenciales se ejecutan con
   `devkit secrets run -- <comando>`.
5. Si dos identificadores que deberían coincidir (contexto, cuenta, bóveda) no
   coinciden, la acción se rechaza y se pregunta. Nunca se "corrige" cambiando
   el identificador.
6. Ningún valor de secreto va a archivos, salida, logs, commits ni
   documentación. Los agentes no leen `.env` reales ni usan `op read`,
   `op item get` u `op run` directos.
7. Un secreto que llegó a git se rota. Limpiar el historial requiere
   confirmación explícita.

```yaml
# .devkit.yml (sin secretos, se versiona)
context: empresa-proyecto-dev
account: empresa.1password.com
vault: empresa-proyecto-dev
required:
  - PROYECTO_DB_URL
```
```
# .env.tpl (solo referencias, se versiona)
PROYECTO_DB_URL=op://empresa-proyecto-dev/db/url
```

Una referencia `op://` solo admite letras sin tilde, dígitos, espacios, `-`,
`_` y `.`; una bóveda con otros caracteres se referencia por su ID.

## Escenarios
- Prefijo: SEC
- **SEC-01** — dado un proyecto sin `.devkit.yml`, cuando corre `doctor`, entonces ERROR.
- **SEC-02** — dado `DEVKIT_CONTEXT` distinto de `context`, cuando corre `run`, entonces no ejecuta.
- **SEC-03** — dada una variable de `required` ausente en `.env.tpl`, cuando corre `doctor`, entonces ERROR.
- **SEC-04** — dado un `.env` rastreado por git, cuando corre `doctor`, entonces ERROR.
- **SEC-05** — dada una referencia a otra bóveda, cuando corre `doctor`, entonces ERROR y esa referencia no se lee.
- **SEC-06** — dada una cuenta de `op` distinta de `account`, cuando corre `doctor`, entonces ERROR.
- **SEC-07** — dada una referencia `op://` heredada en la shell, cuando corre `run`, entonces no llega al comando.
- **SEC-08** — dado cualquier comando del CLI, entonces su salida no contiene valores.

## Ejemplo de referencia
`devkit/secrets/` y `tests/devkit_secrets/` en el dev-toolkit.

## Excepciones conocidas
- `.env.example` con placeholders y claves públicas por diseño.
- CI sin 1Password: se señala y se consulta (CONSULTAR), no se decide por
  cuenta propia.
- El CLI evita errores, no aísla por sí solo: con una sesión de usuario de
  `op`, cualquier proceso puede leer otras bóvedas. El aislamiento real
  requiere una service account limitada a la bóveda del contexto.

## Historial
- Estado: APROBADO
- Creado: 2026-12-14
- Aprobado por: responsable del dev-toolkit (por consulta, plan de `devkit secrets`)
- Última revisión: 2026-12-14
