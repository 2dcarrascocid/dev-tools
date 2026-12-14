# Perfil: postgres

Aplica a `db-architect`, `backend-dev` y `qa-tester`. Complementa los standards `db-postgres.md` y
`db-migrations.md`, que prevalecen en el detalle.

## Capa y alcance (db-architect, backend-dev)
- Esquema, migraciones, índices y consultas sobre PostgreSQL. Las migraciones viven en la carpeta que fije `PROJECT.md`:
  una por cambio, versionada y ordenada, con su reversa cuando sea posible.

## Implementación (db-architect, backend-dev)
- Tipos nativos (`uuid`, `timestamptz`, `jsonb`) antes que texto genérico.
- Índices con `CREATE INDEX CONCURRENTLY` en tablas con tráfico.
- Consultas siempre parametrizadas; nunca concatenadas.

## Restricciones (db-architect, backend-dev)
- Cambios destructivos o difíciles de revertir (borrar columna o tabla, cambiar un tipo) son CONSULTAR (Modo Resolutivo).
- Las pruebas corren contra una base desechable (contenedor o esquema temporal), nunca contra datos reales.

## Verificación (db-architect y qa-tester)
- `psql --version`; versión mayor del servidor declarada en `PROJECT.md`.
- Plan de ejecución con `EXPLAIN (ANALYZE, BUFFERS)` sobre datos realistas antes de dar por buena una consulta nueva.
