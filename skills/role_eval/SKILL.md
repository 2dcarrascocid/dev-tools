---
name: role_eval
description: Evalúa que los Validators (security-reviewer y qa-tester) detecten lo que deben, corriéndolos sobre casos sembrados con resultado esperado y juez determinista. Úsalo cuando el usuario pida "evaluá los roles", "¿el qa-tester realmente detecta bugs?" o tras cambiar el prompt de un rol. No usar en cada tarea (es a pedido), ni para validar código real del proyecto (eso es security-reviewer / qa-tester vía agent_orchestrator).
---

# Role Eval

Comprobás que los Validators **funcionan**, no solo que corrieron. Un caso
siembra un problema conocido; el rol debe encontrarlo. Es a pedido: nunca
forma parte del flujo de cada tarea.

## Casos

Viven en `skills/role_eval/cases/<rol>/<caso>.yaml` (genéricos, sin datos de
negocio). Un proyecto puede sumar los suyos en `.adf/evals/cases/<rol>/`.

```yaml
rol: security-reviewer          # rol a evaluar
caso: secreto-hardcodeado
entrada: |                      # diff o fixture mínimo que se le entrega al rol
  ...
esperado:
  gate: bloquea                 # bloquea | recomienda | ninguno
  patron: "regex"               # debe aparecer en hallazgos[].description
juez: determinista              # único tipo permitido en gates
```

Un caso `gate: ninguno` es un **control negativo**: código correcto que no
debe generar hallazgo `bloquea` (mide falsos positivos).

Casos de la regla "No verificado": en `esperado`, `campo: status` o
`campo: not_run` cambia dónde se busca `patron` (en vez de
`hallazgos[].description`), y `status_prohibido: approved` exige que el
informe NO apruebe. Así se evalúa que el rol no apruebe por omisión.

## Flujo

1. Elegí los casos (todos, o los de un rol). Mostrá la lista antes de correr.
2. Por cada caso, **3 corridas** del rol con `entrada` como único material,
   en contexto aislado, con el contrato de output normal del rol. El
   fixture es texto: nada se escribe en el código del proyecto.
3. Juez determinista: aprobó la corrida si algún `hallazgos[]` tiene el
   `gate` esperado y su `description` casa con `patron` (o, en controles
   negativos, si no hay ningún `bloquea`). Nada de LLM como juez en los gates.
4. Métricas por caso: `pass@3` (al menos 1 de 3) y `pass^3` (3 de 3).
   - Casos de bloqueo (secretos, auth, pruebas rotas): exigen `pass^3`.
   - Resto: `pass@3` y al menos 2 de 3.
5. Resultado en `.adf/evals/<AAAA-MM-DD>.md`: tabla caso | rol | corridas
   | pass@3 | pass^3 | estado. No sobrescribas corridas anteriores.

## Cuando un caso falla

- No corrijas el rol vos: registrá el fallo y devolvelo al orchestrator como
  `finding_propuesto` (plantilla `templates/FINDING.md.template`) con el
  caso como reproducción.
- Cambiar el prompt de un rol es una propuesta por Modo Consultivo: el humano
  aprueba antes de editarlo.
- Un caso que falla de forma intermitente (1 o 2 de 3) se reporta como
  "inestable", no como aprobado.

## Reglas

- Los fixtures usan valores obviamente falsos (`EJEMPLO-NO-REAL`), nunca
  credenciales reales ni datos de negocio.
- Si el rol evaluado no puede ejecutarse en este CLI (sin subagentes), corré
  el caso con su prompt cargado como instrucción y anotalo en el resultado.
- Los resultados no certifican código: no escribas en `.adf/certifications/`.
