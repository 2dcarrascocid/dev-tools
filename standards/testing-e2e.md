# Pruebas end-to-end (E2E) estables

Standard genérico del dev-toolkit. En un proyecto se lee desde
`tools/dev-toolkit/standards/testing-e2e.md`. Si el proyecto tiene un
standard local de E2E, prevalece el local y el agente señala la diferencia.
Independiente de la herramienta: los ejemplos usan Playwright, pero aplica
igual a Cypress, WebdriverIO o `integration_test` de Flutter.

---

## Nombre del standard
Qué se prueba de punta a punta, cómo se seleccionan elementos, cómo se espera
y cómo se tratan los tests inestables.

## Cuándo aplica
Toda prueba E2E nueva o modificada (navegador o app real contra la
aplicación levantada). Para qué nivel de prueba corresponde a cada cosa, ver
"Nivel de cada prueba"; ese criterio también lo usa `qa-tester`.

## Criterio (obligatorio, no interpretable)

### Nivel de cada prueba
| Qué se prueba | Nivel |
|---|---|
| Función pura, regla de negocio, utilitario | Unitario |
| Endpoint con su base de datos, consulta, integración con un servicio | Integración |
| Componente o unidad de consulta (SCP) | Componente (sin backend real) |
| Flujo crítico del usuario a través de varias pantallas | **E2E** |

- E2E solo para **flujos críticos**: los que, si se rompen, impiden usar el
  producto (ingreso, alta del objeto principal, pago o envío, y los que el
  proyecto declare en `PROJECT.md`). Lo demás se prueba en un nivel más
  bajo.
- Un caso borde (validación de un campo, un error puntual) no se prueba en
  E2E si se puede probar en unitario o integración.

### Selectores
En este orden, y el siguiente solo si el anterior no sirve:
1. Rol accesible + nombre (`getByRole('button', { name: 'Guardar' })`).
2. Label del campo (`getByLabel('Correo')`).
3. Texto visible estable.
4. `data-testid` (último recurso; se agrega al componente con ese fin).

Nunca selectores por clase CSS, estructura del DOM (`div > span:nth-child`)
ni XPath posicional.

### Esperas
- **Nunca** una espera fija (`sleep`, `waitForTimeout(5000)`).
- Se espera una condición: un elemento visible, una respuesta de red
  concreta, una URL. Las aserciones con reintento automático de la
  herramienta cuentan como espera.

### Datos y aislamiento
- Cada test crea sus propios datos (por API o seed) y no depende del orden
  ni de lo que dejó otro test.
- Datos con identificador único por corrida (sufijo aleatorio) para poder
  correr en paralelo.
- Sesión: se reutiliza un estado de login guardado por fixture, no se hace
  login por UI en cada test (salvo el test del login).

### Entorno
- Nunca contra producción. Ningún E2E dispara efectos reales (cobros,
  correos o notificaciones a personas reales, llamadas a terceros con costo):
  esos servicios van en modo sandbox o simulados.
- URL base por variable de entorno, nunca escrita en el test.

### Fallas e inestabilidad
- Evidencia **solo al fallar**: traza, captura de pantalla y video si la
  herramienta lo permite, guardados como artefacto del CI.
- Reintentos solo en CI y como máximo 2. Un test que pasa solo al
  reintentar es **inestable**, no aprobado: se reporta.
- Un test inestable se pone en cuarentena (`fixme`/`skip`) con el motivo, la
  fecha y un frente ⏳ en `ESTADO.md` (o el id de issue del proyecto). Nunca
  se borra ni se deja en cuarentena sin registro.

## Escenarios
<!-- Los tests llevan el ID, ej. `test("ETE-01: ingreso con credenciales válidas")`.
     ETE-02..05 los verifica qa-tester leyendo el código de los tests. -->
- Prefijo: ETE
- **ETE-01** — dado un flujo crítico tocado por la tarea, entonces tiene al
  menos un test E2E que lo recorre de punta a punta.
- **ETE-02** — dados los tests E2E nuevos, ninguno usa una espera fija.
- **ETE-03** — dados los tests E2E nuevos, ninguno selecciona por clase CSS,
  estructura del DOM o XPath posicional.
- **ETE-04** — dado cualquier test E2E nuevo, cuando se corre solo o en otro
  orden, entonces pasa igual (no depende de otro test).
- **ETE-05** — dado un test en cuarentena, entonces tiene motivo, fecha y
  frente registrado.

## Ejemplo de referencia
Sin caso aplicado en el toolkit. Ejemplo neutro (Playwright):

```ts
test('ETE-01: alta de un item desde el listado', async ({ page, api }) => {
  const nombre = `item-${crypto.randomUUID().slice(0, 8)}`;   // dato propio
  await page.goto('/items');
  await page.getByRole('button', { name: 'Nuevo item' }).click();
  await page.getByLabel('Nombre').fill(nombre);
  await page.getByRole('button', { name: 'Guardar' }).click();
  await expect(page.getByRole('row', { name: nombre })).toBeVisible(); // espera por condición
});
```

## Excepciones conocidas
- Proyecto sin E2E configurado: no se exige ETE-01; `qa-tester` lo reporta
  como "madurez" (`recomienda` en `gradual`).
- Pruebas visuales (capturas comparadas): se rigen por la herramienta del
  proyecto; este standard no las cubre.
- Caso no contemplado acá: se señala y se espera indicación.

## Historial
- Estado: APROBADO
- Creado: 2026-11-18
- Aprobado por: responsable del dev-toolkit (evaluación de ECC, Fase 1)
- Última revisión: 2026-11-18
