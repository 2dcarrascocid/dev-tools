# Perfil: angular-ngrx

Aplica a `frontend-dev`, `security-reviewer` y `qa-tester`.

## Capa y alcance (frontend-dev)
- Aplicación web con Angular en `src/app/`, con estado en NgRx.

## Implementación (frontend-dev)
- Por feature: `src/app/features/<dominio>/` con su store (actions, reducer, selectors, effects). Lo compartido en `src/app/shared/`.
- Las llamadas al backend van solo en effects o servicios de datos; los componentes leen selectors y no inyectan servicios HTTP (SCP).
- Suscripciones con el pipe `async` o `takeUntilDestroyed`.
- UI con ui-ux-pro-max: `... search.py "<componente>" --stack angular`.

## Restricciones (frontend-dev)
- Estado inmutable; sin lógica de negocio en los reducers más allá de transformar estado.
- Sin `bypassSecurityTrust*` salvo justificación registrada.

## Verificación (frontend-dev y qa-tester)
- Pruebas: `ng test --watch=false` · lint: `ng lint` · build: `ng build`.

## Revisión de seguridad (security-reviewer)
- Buscar `bypassSecurityTrust*`, `innerHTML` y plantillas construidas con input del usuario.
