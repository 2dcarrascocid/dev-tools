---
name: azdo_testplans
description: Vincula los resultados de pruebas automatizadas con Azure Test Plans (build, commit y artefactos) mediante la marca [TC<id>] en el nombre de cada prueba, y convierte reportes a JUnit y Cobertura cuando el stack no los emite. Úsalo cuando el usuario pida "conectar las pruebas con Test Plans", "trazabilidad de pruebas" o "publicar cobertura en Azure DevOps". Requiere azdo_core (PAT). No sirve para ejecutar las pruebas.
---

# Azure DevOps — Test Plans

Comandos: `adf azdo reportes` (convierte) y `adf azdo testplan` (vincula). El lenguaje del proyecto no importa: lo único que se lee es un reporte JUnit.

## 1. Tener un JUnit (y Cobertura)
La mayoría de los stacks ya lo emiten: `jest-junit` o el reportero de vitest, `pytest --junitxml`, Maven y Gradle (surefire), el reportero `junit` de `node --test`. Si el tuyo no, hay adaptadores:

| Entrada | Comando |
|---|---|
| Flutter: `flutter test --file-reporter json:tests.json` | `adf azdo reportes --flutter-json tests.json` → `junit.xml` |
| lcov (Dart, Istanbul/Jest, gcov…) | `adf azdo reportes --lcov lcov.info` → `cobertura.xml` |

La salida va a `.adf/azdo/reportes/` (o `--salida`). Para otros formatos (TRX, etc.) usa su conversor a JUnit.

## 2. Marcar las pruebas
Escribe el id del Test Case en el nombre: `[TC123]` (sin distinguir mayúsculas; vale `[TC-123]`). Una prueba puede llevar varias marcas. Con varias pruebas por caso gana el peor resultado (`Failed` > `Passed` > `NotExecuted`). Los casos sin prueba quedan sin tocar.

## 3. Vincular
```
adf azdo testplan --plan 10 --suite 11 --build-id 456 --junit junit.xml [--apply]
```
`--plan`, `--suite` y `--build-id` salen por defecto de `TEST_PLAN_ID`, `TEST_SUITE_ID` y `BUILD_BUILDID`. Sin plan o suite no hace nada y avisa.

- **Sin `--apply` solo lee la suite y muestra lo que haría.** Muestra al usuario el resultado y espera su aprobación.
- Con `--apply`: crea (o reutiliza) el Test Run `Automatizado build <id> · suite <id>`, completa los resultados, adjunta `trazabilidad.json` (versión, commit, artefactos) y etiqueta el build con `testplan-<plan>-run-<run>`.
- Es repetible: la segunda corrida actualiza el mismo run, sin duplicar ni volver a adjuntar.
- Avisa de los `[TC]` que no están en la suite y de los casos de la suite sin prueba. Si ningún caso de la suite tiene prueba, no crea el run.
- La versión de la app se detecta de `pubspec.yaml`, `package.json`, `pyproject.toml` o `VERSION`; `--version-app` la fija.

## Permisos
PAT con Test Management (lectura y escritura) y Build (lectura y ejecución). La etiqueta del build es accesoria: si falla por permiso, queda como aviso. La identidad de build necesita *Manage test plans* y *Create test runs* sobre el proyecto.

## Límites
- Los puntos de la suite se leen en una sola página; una suite muy grande podría quedar incompleta (sin verificar).
- Cobertura: solo líneas, no ramas.
- Sin verificar contra una organización real: hoy no hay Test Plans donde probar.
