# Diseño de schema e índices en PostgreSQL

Standard genérico del dev-toolkit. En un proyecto se lee desde
`tools/dev-toolkit/standards/db-postgres.md`. Si el proyecto tiene un
standard local de base de datos, prevalece el local y el agente señala la
diferencia.

---

## Nombre del standard
Tipos de datos, claves, índices y patrones de consulta en PostgreSQL.

## Cuándo aplica
Solo si el motor del proyecto (archivo de contexto / `PROJECT.md`) es
**PostgreSQL**, incluido PostgreSQL gestionado (ej. Supabase). Toda tabla,
columna, índice, política de acceso por fila o consulta nueva. Para cómo se
aplica el cambio, ver `db-migrations.md`.

## Criterio (obligatorio, no interpretable)

### Tipos
| Dato | Tipo | No usar |
|---|---|---|
| Fecha y hora | `timestamptz` | `timestamp` sin zona |
| Texto | `text` (+ `CHECK (length(col) <= n)` si hay tope) | `varchar(255)` "por costumbre" |
| Dinero / decimales exactos | `numeric(p, s)` | `real`, `double precision`, `money` |
| Booleano | `boolean` | `int`, `char(1)`, `'S'/'N'` |
| Documento semiestructurado | `jsonb` | `json`, `text` con JSON |
| Enumeración chica y estable | `text` + `CHECK (col IN (...))` | `int` mágico |

### Claves primarias
- `bigint GENERATED ALWAYS AS IDENTITY`, o `uuid` si el id se genera fuera
  de la base o se expone y no debe ser adivinable. Si es `uuid` en una tabla
  grande, versión ordenable por tiempo (v7) cuando la versión de PostgreSQL o
  la librería del proyecto la tienen.
- Nunca `serial` en tablas nuevas.
- Columnas `created_at timestamptz NOT NULL DEFAULT now()` en toda tabla de
  negocio (las usa `paginacion-cursor.md`).

### Integridad
- Toda relación es una `FOREIGN KEY` con `ON DELETE` explícito (`RESTRICT`
  por defecto; `CASCADE` solo con motivo en el output).
- **Toda FK lleva índice** sobre sus columnas (PostgreSQL no lo crea solo).
- Reglas de unicidad como `UNIQUE` en la base, no solo en la aplicación.

### Índices
- Compuesto: primero las columnas de igualdad, después las de rango u orden.
  `WHERE status = ? AND created_at > ?` → `(status, created_at)`.
- Parcial cuando la consulta filtra siempre por la misma condición:
  `... WHERE deleted_at IS NULL`.
- `INCLUDE` (covering) solo si una consulta frecuente lo justifica.
- `jsonb` consultado con `@>` o búsqueda de texto completo → `GIN`.
- Series de tiempo muy grandes y append-only → `BRIN` sobre la fecha.
- Un índice nuevo se justifica con la consulta que lo usa (en el output).

### Consultas
- Siempre parametrizadas; nunca concatenando valores en el SQL.
- Listados: keyset de `paginacion-cursor.md`, nunca `OFFSET`.
- Cola de trabajos: `SELECT … FOR UPDATE SKIP LOCKED` dentro de una
  transacción corta.
- Alta o actualización: `INSERT … ON CONFLICT (…) DO UPDATE`, no
  "leer y después escribir".

### Acceso por fila (RLS)
- Si el proyecto usa RLS: toda tabla expuesta tiene `ENABLE ROW LEVEL
  SECURITY` y al menos una política; una tabla sin política no queda
  expuesta.
- La función de identidad va envuelta en `SELECT` para que se evalúe una vez
  por consulta y no por fila: `USING ((SELECT auth.uid()) = owner_id)`
  (`auth.uid()` es el ejemplo de Supabase; usar la del proyecto).
- La columna de la política (`owner_id`) tiene índice.

## Escenarios
<!-- Los tests llevan el ID, ej. `test("PG-03: owner_id tiene índice")`.
     Se verifican sobre la base de pruebas o con consultas al catálogo
     (pg_constraint, pg_index); lo que no se pudo correr va en not_run. -->
- Prefijo: PG
- **PG-01** — dadas las columnas nuevas de la tarea, ninguna usa
  `timestamp` sin zona, `float`/`real` para importes, ni `serial`.
- **PG-02** — dada una FK nueva, entonces existe un índice cuyas primeras
  columnas son las de la FK.
- **PG-03** — dada una tabla nueva con RLS activo, entonces tiene al menos
  una política y la columna que usa la política tiene índice.
- **PG-04** — dado un índice compuesto nuevo, entonces su orden es
  igualdad → rango, según la consulta declarada en el output.
- **PG-05** — dada una regla de unicidad del dominio, cuando se inserta un
  duplicado, entonces la base lo rechaza (constraint `UNIQUE`).

## Ejemplo de referencia
Sin caso aplicado en el toolkit. Ejemplo neutro:

```sql
CREATE TABLE items (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  owner_id    bigint NOT NULL REFERENCES owners(id) ON DELETE RESTRICT,
  status      text   NOT NULL CHECK (status IN ('active', 'archived')),
  amount      numeric(12, 2) NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now(),
  deleted_at  timestamptz
);
CREATE INDEX items_owner_id_idx ON items (owner_id);                      -- FK
CREATE INDEX items_list_idx ON items (owner_id, created_at DESC, id DESC)
  WHERE deleted_at IS NULL;                                               -- listado
```

## Excepciones conocidas
- Tablas heredadas: se reporta el desvío como hallazgo, no se cambian tipos
  en silencio (un cambio de tipo es una migración de alto riesgo).
- Tablas de staging o de importación temporal: pueden ir sin FK ni RLS, con
  motivo en el output.
- Tuning del servidor (`max_connections`, `work_mem`, etc.): fuera de
  alcance; es operación, no desarrollo.
- Caso no contemplado acá: se señala y se espera indicación.

## Historial
- Estado: APROBADO
- Creado: 2026-11-18
- Aprobado por: responsable del dev-toolkit (evaluación de ECC, Fase 1)
- Última revisión: 2026-11-18
