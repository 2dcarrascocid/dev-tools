# Diseño de API HTTP (recursos, códigos, errores y contratos)

Standard genérico del dev-toolkit. En un proyecto se lee desde
`tools/dev-toolkit/standards/api-design.md`. Si el proyecto tiene un standard
local de API, prevalece el local y el agente señala la diferencia.

---

## Nombre del standard
Diseño de endpoints HTTP/JSON: recursos, métodos, códigos de estado, formato
de éxito y de error, y compatibilidad de contratos.

## Cuándo aplica
Todo endpoint HTTP/JSON **nuevo** del backend, y todo cambio en el contrato
de uno existente. Un endpoint existente que no lo cumple se reporta como
hallazgo; no se cambia su forma en silencio (ver "Compatibilidad").
No aplica a GraphQL, gRPC ni WebSockets.

## Criterio (obligatorio, no interpretable)

### Recursos y URLs
- Sustantivos en **plural** y **kebab-case**, sin verbos:
  `/items`, `/items/{id}`, `/item-categories`. Nunca `/getItems` ni
  `/item_categories`.
- Pertenencia como sub-recurso, máximo un nivel: `/owners/{id}/items`.
- Filtros, orden y búsqueda por query string: `/items?status=active`.
- Acción que no es CRUD: `POST /items/{id}/<accion>` (ej. `/cancel`). Es la
  única forma admitida de verbo en la URL.

### Métodos
| Método | Uso | Idempotente |
|---|---|---|
| `GET` | Leer. Nunca modifica estado. | Sí |
| `POST` | Crear o ejecutar una acción. | No |
| `PUT` | Reemplazo completo. | Sí |
| `PATCH` | Modificación parcial. | No (salvo que se diseñe) |
| `DELETE` | Borrar. Repetirlo no es error. | Sí |

### Códigos de estado
| Código | Cuándo | `error.code` base |
|---|---|---|
| `200` | Lectura o modificación con cuerpo. | — |
| `201` | Creación. Con header `Location` al recurso nuevo. | — |
| `204` | Éxito sin cuerpo (ej. `DELETE`). | — |
| `400` | Input inválido o mal formado (body, query, path, headers). | `VALIDATION_ERROR`, `INVALID_LIMIT`, `INVALID_CURSOR` |
| `401` | No autenticado: falta credencial, o es inválida o expiró. | `UNAUTHENTICATED` |
| `403` | Autenticado sin permiso sobre un recurso cuya existencia el cliente **ya conoce** (ej. lo puede leer pero no editar). | `FORBIDDEN` |
| `404` | Recurso inexistente **o ajeno**. Misma respuesta en los dos casos, para no revelar que existe. | `NOT_FOUND` |
| `409` | Conflicto de estado o duplicado (clave única, transición inválida, versión desactualizada). | `CONFLICT` |
| `429` | Límite de uso excedido. Con header `Retry-After`. | `RATE_LIMITED` |
| `500` | Falla inesperada. | `INTERNAL_ERROR` |
| `503` | Dependencia caída o sobrecarga temporal. Con `Retry-After` si se conoce. | `SERVICE_UNAVAILABLE` |

- No se usa `422`: toda falla de validación es `400`.
- Nunca `200` con un error en el cuerpo.
- La autorización se verifica en el servidor, por recurso, en cada request.
  Nunca se deduce de lo que la UI muestra u oculta.

### Formato de éxito
```json
{ "data": { "id": "…", "createdAt": "2026-01-15T13:42:00.123Z" } }
```
- Listados: forma de `paginacion-cursor.md` (`{ "data": [...], "next": … }`).

### Formato de error
```json
{
  "error": {
    "code": "VALIDATION_ERROR",
    "message": "Hay campos inválidos.",
    "details": [
      { "field": "email", "code": "INVALID_FORMAT", "message": "Formato de correo inválido." }
    ],
    "traceId": "4f1c2a9e7b3d"
  }
}
```
- `code`: obligatorio, `UPPER_SNAKE_CASE`, estable. Es parte del contrato:
  cambiarlo rompe a los clientes. Los clientes deciden por `code`, nunca por
  `message`.
- `message`: obligatorio, para humanos.
- `details`: opcional, solo en `400`, uno por campo (`field` con la ruta del
  campo, ej. `items[0].qty`).
- `traceId`: opcional, string. Si está, es el mismo id que queda en el log del
  request, para correlacionar.
- Los códigos de la tabla de arriba son la base. Un código nuevo se agrega al
  catálogo del proyecto (no se inventa por endpoint).

### Errores 500
- `message` genérico (ej. "Error interno."), **nunca** stack trace, mensaje
  de excepción, SQL, nombres de tablas, rutas de archivo ni versiones.
- El detalle va solo al log del servidor, con el `traceId` si existe.

### Campos y fechas
- Campos JSON en **camelCase**, salvo que el proyecto tenga otra convención
  local declarada (en ese caso, la local, en todos los endpoints).
- Fechas y horas en **ISO 8601 UTC** con `Z`:
  `2026-01-15T13:42:00.123Z`. Fechas sin hora: `2026-01-15`.
- Solo se leen del body los campos declarados en el schema de entrada; un
  campo no declarado nunca se copia a la entidad (asignación masiva).

### Validación de entrada
- Todo input externo (path, query, body, headers) se valida con un schema en
  el borde, antes de la lógica. Lista de permitidos, no de prohibidos.
- Falla de validación → `400` `VALIDATION_ERROR` con `details`.

### Paginación
Consistente con `paginacion-cursor.md`:
- Request: `GET /items?limit=<n>&next=<cursor>`; sin `next` es la primera
  página.
- Respuesta: `{ "data": [...], "next": "<cursor opaco>" | null }`, sin total.
- `limit` inválido → `400` `INVALID_LIMIT`; cursor inválido o manipulado →
  `400` `INVALID_CURSOR`. Ambos con el formato de error de arriba.

### Compatibilidad
- **Sin versión nueva** (aditivo): campo nuevo en la respuesta, parámetro
  opcional nuevo, endpoint nuevo, código de error nuevo en un caso que antes
  no existía.
- **Rompe** (versión nueva `/v2/...` o parámetro explícito, coordinado vía
  orchestrator): quitar o renombrar un campo, cambiar su tipo, volver
  obligatorio un parámetro, cambiar un status o un `error.code` existente,
  cambiar la forma del envelope.
- Los clientes ignoran los campos desconocidos.
- Si el proyecto tiene capa mobile, todo cambio que rompe se avisa
  explícitamente en `api_contract`: las apps instaladas no se actualizan a la
  vez.

## Escenarios
<!-- Por endpoint, con el ID y el endpoint en el nombre del test, ej.
     `it("API-02 POST /items: 400 con details por campo")`. -->
- Prefijo: API
- **API-01** — dado un `POST` de creación válido, entonces responde `201`,
  header `Location` al recurso y cuerpo `{ "data": … }`.
- **API-02** — dado un body con un campo inválido, entonces responde `400`
  con `error.code: VALIDATION_ERROR` y un `details` con ese `field`.
- **API-03** — dado un request sin credencial o con una inválida, entonces
  responde `401` `UNAUTHENTICATED`.
- **API-04** — dado un recurso de otro dueño, entonces responde `404`
  `NOT_FOUND`, idéntico al de un id inexistente.
- **API-05** — dado un alta que viola una clave única o una transición de
  estado inválida, entonces responde `409` `CONFLICT`.
- **API-06** — dado un error inesperado en el servidor, entonces responde
  `500` `INTERNAL_ERROR` con `message` genérico, sin stack ni detalle
  interno; si hay `traceId`, coincide con el del log.
- **API-07** — dada una respuesta con fechas, entonces van en ISO 8601 UTC
  con `Z` y los campos en camelCase (o en la convención local declarada).
- **API-08** — dado un body con un campo no declarado (ej. `role`), entonces
  ese campo no se persiste.

## Ejemplo de referencia
Sin caso aplicado en el toolkit. Pseudocódigo neutro del manejador de
errores central:

```ts
function onError(err, req, res) {
  if (err instanceof ValidationError) {
    return res.status(400).json({ error: {
      code: 'VALIDATION_ERROR', message: 'Hay campos inválidos.',
      details: err.fields, traceId: req.traceId } });
  }
  if (err instanceof DomainError) {          // NOT_FOUND, CONFLICT, …
    return res.status(err.status).json({ error: {
      code: err.code, message: err.message, traceId: req.traceId } });
  }
  log.error({ traceId: req.traceId, err });  // detalle solo en el log
  return res.status(500).json({ error: {
    code: 'INTERNAL_ERROR', message: 'Error interno.', traceId: req.traceId } });
}
```

## Excepciones conocidas
- Webhooks o integraciones cuyo formato impone un tercero: se respeta el del
  tercero y se declara en `api_contract`.
- Descarga de archivos y streaming: el cuerpo no va en `{ "data": … }`; los
  errores sí usan el formato de error.
- Health checks y endpoints de infraestructura (`/health`, `/ready`).
- Convención local declarada (ej. snake_case en JSON): prevalece la local.
- Caso no contemplado acá: se señala y se espera indicación, no se decide por
  cuenta propia.

## Historial
- Estado: APROBADO
- Creado: 2026-11-18
- Aprobado por: responsable del dev-toolkit (evaluación de ECC, Fase 1)
- Última revisión: 2026-11-18
