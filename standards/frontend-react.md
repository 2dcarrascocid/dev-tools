# React: hooks, estado y pruebas de componentes

Standard genérico del dev-toolkit. En un proyecto se lee desde
`tools/dev-toolkit/standards/frontend-react.md`. Si el proyecto tiene un
standard local de React, prevalece el local y el agente señala la
diferencia. Complementa a `separacion-consulta-presentacion.md` (SCP), que
define unidades de consulta, presentación y contenedores: acá no se repite.

---

## Nombre del standard
Uso de hooks, ubicación del estado y pruebas de componentes en React.

## Cuándo aplica
Solo si el frontend del proyecto es **React** (incluye Next.js, Remix y
Vite + React). Todo componente, hook o test de componente nuevo. El código
existente que no lo cumple se reporta como hallazgo, sin refactor masivo.

## Criterio (obligatorio, no interpretable)

### Hooks
- Siempre al inicio del componente o del hook, nunca dentro de `if`, loops,
  callbacks ni después de un `return` anticipado. El lint
  `react-hooks/rules-of-hooks` y `react-hooks/exhaustive-deps` en error, si
  el proyecto tiene ESLint.
- `useEffect` es solo para sincronizar con algo externo (suscripción, API
  del navegador, librería no React). **No** se usa para:
  - estado derivado: se calcula durante el render;
  - transformar datos para mostrarlos: se calcula durante el render;
  - reaccionar a un evento del usuario: va en el handler del evento;
  - resetear estado cuando cambia una prop: `key` en el padre.
- Todo efecto con suscripción, intervalo, listener o request **limpia** en
  su `return` (`unsubscribe`, `clearInterval`, `AbortController.abort()`).
- Las dependencias de un efecto se listan todas. Silenciar
  `exhaustive-deps` exige un comentario con el motivo en esa línea.
- `useMemo` / `useCallback` no se usan por defecto. Solo si: el valor va a
  un hijo memoizado y su identidad importa, es dependencia de otro hook, o
  hay una medición que muestra que el cálculo es caro.

### Dónde vive el estado
1. Lo usa un componente → `useState` en ese componente.
2. Lo usan un padre y algunos hijos → en el ancestro común, por props.
3. Lo leen muchos componentes y cambia poco (tema, sesión, idioma) →
   Context.
4. Datos del servidor → la unidad de consulta de SCP, con el patrón de caché
   del proyecto. No se copian a un store global.
5. Estado de cliente compartido que cambia seguido → el store que ya use el
   proyecto. Nunca se introduce otro.
- Lo que se puede calcular a partir de otro estado no se guarda como estado.
- Filtros, orden y página que el usuario podría compartir van en la URL.

### Pruebas de componentes
- Se prueba lo que el usuario ve y hace, no la implementación: nada de
  inspeccionar estado interno, props de los hijos ni cuántas veces se
  renderizó.
- Queries en este orden: `getByRole` → `getByLabelText` → `getByText` →
  `getByTestId` (último recurso). Nunca `container.querySelector`.
- Interacción con `userEvent` (con `await`), no `fireEvent`.
- Lo asíncrono con `findBy*` / `waitFor`, nunca `setTimeout`.
- La red se simula **a nivel de red** (ej. MSW) y un request sin simular
  hace fallar el test (`onUnhandledRequest: 'error'`). No se simula React ni
  los hooks del framework.
- Snapshots del DOM no cuentan como test de comportamiento.
- Los providers (router, caché de consultas, tema) se envuelven en una
  utilidad de render compartida del proyecto, no en cada test.

## Escenarios
<!-- Los tests llevan el ID, ej. `it("RCT-03: ItemForm envía con userEvent")`.
     RCT-01 y RCT-02 los verifica qa-tester leyendo el código. -->
- Prefijo: RCT
- **RCT-01** — dado el código nuevo, ningún `useEffect` calcula estado
  derivado ni responde a un evento del usuario.
- **RCT-02** — dado un efecto nuevo con suscripción, intervalo, listener o
  request, entonces devuelve una función de limpieza.
- **RCT-03** — dado un test de componente nuevo, entonces usa queries por
  rol o label (o justifica `getByTestId`) e interactúa con `userEvent`.
- **RCT-04** — dado un test de componente que hace un request, cuando el
  request no está simulado, entonces el test falla.
- **RCT-05** — dado un efecto con request, cuando el componente se desmonta
  antes de la respuesta, entonces el request se aborta y no hay
  actualización de estado posterior.

## Ejemplo de referencia
Sin caso aplicado en el toolkit. Ejemplo neutro:

```tsx
// Estado derivado: se calcula, no se sincroniza.
const total = items.reduce((s, i) => s + i.qty, 0);   // ✔
// useEffect(() => setTotal(...), [items])            // ✘

// Efecto con limpieza.
useEffect(() => {
  const ctrl = new AbortController();
  fetchThing(id, { signal: ctrl.signal }).then(setThing).catch(ignoreAbort);
  return () => ctrl.abort();
}, [id]);

// Test.
it('RCT-03: ItemForm envía el nombre', async () => {
  const user = userEvent.setup();
  const onSubmit = vi.fn();
  render(<ItemForm onSubmit={onSubmit} />);
  await user.type(screen.getByLabelText('Nombre'), 'Uno');
  await user.click(screen.getByRole('button', { name: 'Guardar' }));
  expect(onSubmit).toHaveBeenCalledWith({ nombre: 'Uno' });
});
```

## Excepciones conocidas
- Componentes de clase heredados: se reportan, no se convierten salvo que la
  tarea los modifique de forma no trivial.
- Server Components (Next.js App Router): no tienen hooks de estado; aplica
  "Pruebas de componentes" solo a los Client Components.
- Proyecto sin ESLint: las reglas de hooks se verifican en la revisión.
- Caso no contemplado acá: se señala y se espera indicación.

## Historial
- Estado: APROBADO
- Creado: 2026-11-18
- Aprobado por: responsable del dev-toolkit (evaluación de ECC, Fase 1)
- Última revisión: 2026-11-18
