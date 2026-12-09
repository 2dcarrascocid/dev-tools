# Certificaciones: cómo se leen

Un YAML por ruta en `.adf/certifications/<ruta-normalizada>.yaml` (con el repo
hijo como prefijo en topología B). Lo escribe `log.sh`; no se edita a mano.
Antes de tocar una ruta, cualquier agente (de cualquier CLI) revisa
`.adf/certifications/` para esa ruta.

**Vigencia (obligatorio antes de confiar en una certificación):** en el repo
donde está la ruta, correr

```bash
git log --oneline <commit>..HEAD -- <files_touched>
```

Si devuelve algún commit, la certificación está **vencida**: esos archivos
cambiaron después de certificarse y no sirve para saltarse trabajo. Si el
comando falla (por ejemplo, el `commit` no existe en ese repo), también se
trata como vencida.

Solo con una certificación vigente:
- Si tiene el mismo `standard_applied` (las tres listas) y `tests_passed: true`, el agente
  parte de ese estado certificado en vez de rehacer el trabajo.
- Si el standard cambió después de la `date` del registro, lo trata como
  vencido y lo señala, en vez de asumir que sigue vigente.
- Un `provisional/<tema>` **rechazado** vence la certificación. Uno
  **aprobado** se lee como el local `standards/<tema>.md` (mismo criterio).
- Si dos sesiones en paralelo tocan rutas hermanas, la segunda sabe qué ya se
  hizo sin leer commits a mano.

Alcance: un YAML por ruta alcanza. Sin schema validator ni dashboard hasta
que el volumen lo justifique.

- `validated_by: adf_gate`: ningún Validator la revisó, solo la puerta
  determinista (`validators_not_run` dice cuáles). No la trates como revisada
  por `security-reviewer` o `qa-tester`.
- Una certificación anterior con `standard_applied` como texto se lee como
  `local` o `generic` según la ruta. Sin `provisional`, es `provisional: []`.
