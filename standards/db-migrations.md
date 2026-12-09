# Migraciones de base de datos seguras y reversibles

Standard genérico del dev-toolkit. En un proyecto se lee desde
`tools/dev-toolkit/standards/db-migrations.md`. Si el proyecto tiene un
standard local de migraciones, prevalece el local y el agente señala la
diferencia. Los comandos de cada herramienta (ORM, CLI de migraciones) se
toman de la versión real del proyecto ("Versión antes de opinar").

---

## Nombre del standard
Migraciones de schema y de datos: versionadas, inmutables una vez
desplegadas, sin bloqueos largos y con cambios que rompen en etapas.

## Cuándo aplica
Toda tarea de `db-architect` que crea o modifica tablas, columnas, índices,
constraints o datos existentes, en cualquier motor relacional. Los puntos
marcados **(PostgreSQL)** aplican solo si ese es el motor del proyecto (ver
también `db-postgres.md`).

## Criterio (obligatorio, no interpretable)

### Reglas generales
- Todo cambio de schema o de datos es un **archivo de migración**
  versionado. Nunca SQL a mano contra un entorno compartido.
- Una migración que ya corrió en un entorno compartido (staging, producción)
  **no se edita**: la corrección es una migración nueva.
- En producción se avanza, no se retrocede: revertir es otra migración hacia
  adelante. Cada migración trae su `down` o se marca `irreversible` con el
  motivo en el archivo y en el output.
- **Schema y datos van en migraciones separadas**: el DDL en una, el backfill
  en otra.
- Toda migración destructiva (`DROP`, `TRUNCATE`, cambio de tipo con pérdida,
  borrado de datos) se marca **alto riesgo** en el output, con el plan de
  vuelta atrás.

### Agregar una columna a una tabla con datos
- Nullable, o con un default constante: no reescribe la tabla.
- `NOT NULL` sin default sobre una tabla con filas **falla**. El orden es:
  1. agregar la columna nullable;
  2. backfill (migración de datos aparte);
  3. `SET NOT NULL` (en PostgreSQL 12+, en tablas grandes: primero un
     `CHECK (col IS NOT NULL) NOT VALID`, después `VALIDATE CONSTRAINT`;
     así `SET NOT NULL` no vuelve a recorrer la tabla).
- **(PostgreSQL)** un default volátil (`now()`/`clock_timestamp()` por fila,
  `random()`) reescribe la tabla: se evita en tablas grandes.

### Índices en tablas existentes
- **(PostgreSQL)** `CREATE INDEX CONCURRENTLY` (y `DROP INDEX
  CONCURRENTLY`). No corre dentro de una transacción: va en una migración
  propia, con la transacción desactivada según la herramienta.
- Otros motores: la opción en línea equivalente del motor, si existe; si no,
  se declara el bloqueo esperado en el output.
- Un índice creado concurrentemente que falla queda `INVALID`: la migración
  lo borra antes de reintentar (`DROP INDEX IF EXISTS`).

### Bloqueos
- Toda migración de schema sobre una tabla con datos fija un tiempo máximo
  de espera de lock (**(PostgreSQL)** `SET lock_timeout = '5s'` al inicio) y
  mantiene la transacción corta: si no consigue el lock, falla y se
  reintenta, en vez de bloquear la tabla en cola.

### Renombrar o borrar (expandir y contraer)
Un rename o un borrado que usa la aplicación nunca se hace en un solo paso.
1. **Expandir**: agregar la columna o tabla nueva.
2. La aplicación escribe en las dos y lee la vieja (deploy).
3. Backfill por lotes y verificar que no hay diferencias (`IS DISTINCT FROM`).
4. La aplicación lee la nueva y sigue escribiendo las dos (deploy).
5. La aplicación deja de usar la vieja (deploy).
6. **Contraer**: borrar la vieja en una migración aparte, después de la
   ventana de vuelta atrás.

Borrar una columna: primero se saca del código y se despliega; el `DROP` va
en el deploy siguiente.

### Backfill de datos
- Por lotes acotados (por rango de clave primaria), cada lote en su propia
  transacción. Nunca un `UPDATE` de toda la tabla en una sola transacción.
- Idempotente: se puede volver a correr sin duplicar ni pisar valores
  (condición `WHERE` que excluye las filas ya hechas).
- El valor se copia en el mismo `UPDATE` (`SET nueva = vieja`), nunca se lee
  a la aplicación y se escribe después (queda desactualizado).

## Escenarios
<!-- Los tests llevan el ID, ej. `test("MIG-02: up + down + up deja el mismo schema")`.
     Si el proyecto no tiene tests de migraciones, el Specialist corre la
     verificación y la reporta; lo que no pudo correr va en not_run. -->
- Prefijo: MIG
- **MIG-01** — dada la migración nueva, cuando se aplica sobre una base con
  las migraciones anteriores, entonces termina sin error.
- **MIG-02** — dada una migración reversible, cuando se aplica `up`, luego
  `down` y luego `up`, entonces el schema final es igual al de aplicar solo
  `up`.
- **MIG-03** — dada una columna `NOT NULL` nueva en una tabla con filas,
  entonces se crea en etapas (nullable → backfill → constraint) y ninguna
  migración falla con filas existentes.
- **MIG-04** — dado un índice nuevo sobre una tabla existente (PostgreSQL),
  entonces usa `CONCURRENTLY` en una migración sin transacción.
- **MIG-05** — dado un backfill, cuando se corre dos veces, entonces el
  resultado es el mismo que corriéndolo una vez.
- **MIG-06** — dado el conjunto de cambios de la tarea, ninguna migración ya
  desplegada fue editada (solo hay archivos nuevos).

## Ejemplo de referencia
Sin caso aplicado en el toolkit. Ejemplo neutro (PostgreSQL), tres
migraciones para una columna `status NOT NULL`:

```sql
-- 001_items_add_status.sql            (schema)
SET lock_timeout = '5s';
ALTER TABLE items ADD COLUMN status text;

-- 002_items_backfill_status.sql       (datos, por lotes, idempotente)
UPDATE items SET status = 'active'
WHERE id > :desde AND id <= :hasta AND status IS NULL;

-- 003_items_status_not_null.sql       (schema)
SET lock_timeout = '5s';
ALTER TABLE items ADD CONSTRAINT items_status_nn CHECK (status IS NOT NULL) NOT VALID;
ALTER TABLE items VALIDATE CONSTRAINT items_status_nn;
ALTER TABLE items ALTER COLUMN status SET NOT NULL;
ALTER TABLE items DROP CONSTRAINT items_status_nn;
```

## Excepciones conocidas
- Tablas nuevas o vacías: no hacen falta etapas, lotes ni `CONCURRENTLY`.
- Entorno local de desarrollo: se pueden resetear y editar migraciones que
  todavía no salieron de la máquina.
- Herramientas que no permiten desactivar la transacción por migración: se
  señala y se espera indicación.
- Caso no contemplado acá: se señala y se espera indicación.

## Historial
- Estado: APROBADO
- Creado: 2026-11-18
- Aprobado por: responsable del dev-toolkit (evaluación de ECC, Fase 1)
- Última revisión: 2026-11-18
