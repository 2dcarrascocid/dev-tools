# Publicar una versión (mantenedor)

El toolkit usa semver (`docs/versionado.md`). Un release es: un commit que fija `VERSION` y
cierra la sección del CHANGELOG, y un tag `vX.Y.Z` sobre ese commit en `main`.

```bash
bash setup/release-check.sh 1.1.0     # solo lee: verifica y te dice qué falta
```

`release-check.sh` comprueba, sin cambiar nada ni subir nada:

1. estás en `main`, con el árbol limpio y al día con `origin/main`;
2. `VERSION` es exactamente la versión pedida;
3. el CHANGELOG tiene la sección `## [X.Y.Z] - AAAA-MM-DD` y «Sin publicar» está vacía;
4. el tag `vX.Y.Z` no existe todavía, ni local ni en el remoto;
5. `agents/dist` coincide con `agents/build.sh` y `check-adf.sh` no tiene FAIL.

Si todo pasa, imprime los dos comandos (tag y push). Los corres tú: publicar es una decisión
humana y el script nunca hace push.

## Pasos

0. Si la versión es MINOR o MAJOR, corre el banco de pruebas y guarda el resultado (`docs/versionado.md`).

1. Rama de release: mueve lo de «Sin publicar» a `## [X.Y.Z] - fecha`, sube `VERSION`, commit
   `chore(release): X.Y.Z`.
2. PR a `main`; espera el CI (ubuntu, macOS y shellcheck) en verde y fusiona.
3. En un `main` al día: `bash setup/release-check.sh X.Y.Z`.
4. `git tag vX.Y.Z && git push origin vX.Y.Z`.
5. Comprueba `https://github.com/<cuenta>/dev-tools/tags`.

Desde el tag, los proyectos en `adf_version: stable` lo reciben al abrir una sesión (PATCH y
MINOR solos; MAJOR con confirmación).

## Elegir el número

| Cambio | Sube |
|---|---|
| Cambia `adf.yaml`, el formato de evidencia o se renombra/elimina un rol, skill o standard | MAJOR |
| Rol, skill, standard, perfil o regla nueva, compatible | MINOR |
| Corrección sin cambio de comportamiento | PATCH |

## Si te equivocaste

- Un tag **no publicado** se borra con `git tag -d vX.Y.Z`.
- Uno **ya publicado** no se mueve: otras máquinas pueden haberlo descargado. Se publica el
  siguiente PATCH con la corrección.
