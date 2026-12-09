# Perfil: vue

Aplica a `frontend-dev`, `security-reviewer` y `qa-tester`.

## Capa y alcance (frontend-dev)
- Aplicación web con Vue 3 (Composition API) en `src/`.

## Implementación (frontend-dev)
- Por feature: `src/features/<dominio>/`; lo compartido en `src/shared/`. Un componente por archivo `.vue`.
- Las consultas al backend van en composables o en el store, no en componentes de presentación (SCP).
- `<script setup>` con tipos. El estado global solo en el store que fije `PROJECT.md` (Pinia por defecto).
- UI con ui-ux-pro-max: `... search.py "<componente>" --stack vue`.

## Restricciones (frontend-dev)
- Nunca `v-html` con contenido no sanitizado.
- Las variables `VITE_*` son públicas: nada secreto.

## Verificación (frontend-dev y qa-tester)
- Pruebas: `npm test` (Vitest) · lint: `npm run lint` · tipos: `npx vue-tsc --noEmit`.

## Revisión de seguridad (security-reviewer)
- Buscar `v-html`, `innerHTML` y enlaces con `javascript:`; revisar que nada de `VITE_*` sea un secreto.
