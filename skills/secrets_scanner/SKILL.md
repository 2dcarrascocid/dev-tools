---
name: secrets_scanner
description: Detecta valores reales (no placeholders) en archivos de ejemplo de entorno (ejm.env, .env.example, .env.sample, .env.template) y archivos con secretos commiteados al historial de git. Úsalo antes de un commit, o cuando el usuario pida "revisá si hay credenciales", "¿se me filtró alguna clave?" o el health check detecte un archivo de ejemplo sospechoso. No usar para revisar la seguridad del código en general (eso es security-reviewer).
---

# Secrets Scanner

Rol de **solo lectura y análisis** — nunca modificás archivos ni credenciales,
solo reportás hallazgos y recomendás la acción.

## Paso 1 — Encontrar archivos de ejemplo/template

Buscar en cada repo del proyecto (raíz y repos hijos) archivos que matcheen:
`ejm.env`, `.env.example`, `.env.sample`, `.env.template`, `*.env.example`.
Estos son los que **deberían** tener placeholders, no valores reales — a
diferencia de `.env`/`.env.local`, que sí tienen secretos reales por diseño y
no se escanean acá (se asume que están en `.gitignore`).

## Paso 2 — Distinguir placeholder de valor real

Correr el clasificador sobre los archivos del paso 1 (ruta de esta skill; en
un proyecto, `tools/dev-toolkit/skills/secrets_scanner/scan.sh`):

```bash
bash tools/dev-toolkit/skills/secrets_scanner/scan.sh <archivo> [<archivo> ...]
```

Devuelve `archivo:línea  CLAVE  patrón  severidad`, **nunca el valor**
(código 1 si hay hallazgos, 0 si no). Clasifica así:

1. **Placeholder** (no alerta): vacío o coincide con la allowlist de
   `placeholders.txt` (`changeme`, `xxx…`, `<…>`, `your-…-here`, `example`,
   `dummy`, `${VAR}`, etc.). En una URL con credenciales se mira la password.
2. **Formato de credencial** (`patterns.txt`): clave privada PEM, AWS
   (`AKIA…`), Google (`GOCSPX-…`, `AIza…`), Stripe (`sk_/rk_live_…`,
   `…_test_…`), OpenAI, Anthropic, GitHub, GitLab, npm, Slack (tokens y
   webhooks), JWT y URL con password.
3. **Nombre sensible** con valor que no es placeholder: `*_SECRET`,
   `*_API_KEY`, `*_TOKEN`, `*PASSWORD*`, `SMTP_PASS`,
   `AWS_SECRET_ACCESS_KEY`.

Revisar además a mano, porque el script no lo cubre:
- **JWT**: decodificar solo el payload (base64url, segunda parte) y mirar
  el claim `role`. `service_role` o equivalente con permisos totales →
  crítica. Una clave pública por diseño (ej. `anon` de Supabase con RLS) →
  baja, igual se reemplaza por placeholder.
- Valor idéntico a uno del `.env` real del mismo repo: fuerte indicio de
  copia por error, aunque no tenga formato reconocible.
- Strings largos aleatorios sin nombre sensible ni formato conocido.

Patrón nuevo: se agrega a `patterns.txt` con un caso positivo y uno negativo
en `tests/secrets_scanner/test-patterns.sh` (lo corre `check-adf.sh`,
check 14). `adf_gate` usa el mismo `patterns.txt` y `placeholders.txt` sobre código
(ver su `SKILL.md`): un patrón nuevo vale para las dos.

## Paso 3 — Confirmar exposición en git

Para cada archivo de ejemplo con valores reales sospechosos:

1. Confirmar si el archivo está en `.gitignore`:
   ```
   git check-ignore -v <archivo>
   ```
   Si está ignorado, el riesgo baja (nunca entró al historial) — igual
   recomendar reemplazar el valor por un placeholder, pero sin urgencia.

2. Si **no** está ignorado, revisar si ya fue commiteado:
   ```
   git log --all --oneline -- <archivo>
   ```
   Si hay commits, el secreto ya quedó en el historial de git — borrarlo del
   archivo hoy NO lo elimina del historial.

## Paso 4 — Reportar

Tabla: archivo | clave sospechosa | ¿ignorado? | ¿commiteado alguna vez? |
severidad | acción recomendada.

- Ignorado + nunca commiteado → severidad baja, acción: "reemplazar por
  placeholder cuando puedas".
- No ignorado + commiteado → severidad crítica, acción: "rotar la credencial
  en el proveedor (Supabase/AWS/etc.) YA, además de limpiar el archivo".

## DON'T
- No mostrar el valor real de la credencial en el reporte — solo el nombre de
  la variable y la clasificación de riesgo.
- No intentar limpiar el historial de git vos mismo (`filter-repo`, etc.) sin
  que el usuario lo pida explícitamente — es una operación destructiva que
  requiere que el usuario entienda las consecuencias (reescribe hashes de
  commits, afecta a quien tenga el repo clonado).
