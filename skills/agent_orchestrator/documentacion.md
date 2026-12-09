# Documentación viva (app_documentation)

Leer solo si existe `docs/manuales/` y la tarea toca funcionalidades,
perfiles, parámetros, variables de entorno, pantallas o despliegue.

- **En el plan**: la actualización de manuales (skill `app_documentation`) es
  una subtarea del Specialist de la capa que cambia (pantallas →
  `frontend-dev`/`mobile-dev`; parámetros, variables y despliegue →
  `backend-dev`), con las secciones sacadas de `matriz_trazabilidad.md`.
- **En `constraints`**: "documentación viva (app_documentation): actualizá las
  secciones y pantallas que indica la matriz y subí la versión, o devolvé
  'Documentación: sin impacto (motivo)'".
- **Antes de cerrar**: verificá que se aplicó la regla de documentación viva
  (manuales, matriz, pantallas a capturar y versión subida con
  `sync.mjs bump`) o que quedó registrado "Documentación: sin impacto
  (motivo)". Si falta, la tarea no se cierra. Los Word y las capturas los
  regenera el hook pre-push del humano; no se generan ni se commitean desde
  la tarea.
