# Gate en el CI de tu proyecto

Los hooks locales se pueden saltar (`--no-verify`). El pipeline del proyecto es la barrera
que no depende de la máquina de cada persona. Esta guía es genérica: adapta ramas, comandos
y herramientas a tu stack. Todo lo que sigue corre sin modelos.

## Qué debe correr, en este orden

1. **Pruebas obligatorias.** El deploy depende de que pasen (sin `continueOnError`, sin `always()`).
2. **Auditoría de dependencias** del gestor que uses (`npm audit --audit-level=high`, `pip-audit`,
   `dotnet list package --vulnerable`, `osv-scanner`…).
3. **Secretos:** `bash tools/dev-toolkit/skills/adf_gate/adf_gate.sh --full --checks secrets --no-write .`
   (exit 1 si hay un secreto; nunca imprime el valor).
4. **Análisis estático de seguridad** (SAST) con la herramienta de tu plataforma (CodeQL, Semgrep, SonarQube…).
5. **`check-adf`:** `bash tools/dev-toolkit/setup/check-adf.sh --project .` (exit ≠ 0 si algo no es coherente; es lo
   mismo que corre `adf check`).

El toolkit se obtiene con un checkout: `tools/dev-toolkit` es un clon del repo del toolkit en un tag `vX.Y.Z`.

## GitHub Actions

```yaml
name: calidad
on: [push, pull_request]
jobs:
  gate:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
        with: { fetch-depth: 0 }
      - name: toolkit
        run: git clone --depth 1 --branch v1.1.0 https://github.com/2dcarrascocid/dev-tools.git tools/dev-toolkit
      - name: pruebas
        run: npm ci && npm test
      - name: dependencias
        run: npm audit --audit-level=high
      - name: secretos
        run: bash tools/dev-toolkit/skills/adf_gate/adf_gate.sh --full --checks secrets --no-write .
      - name: check-adf
        run: bash tools/dev-toolkit/setup/check-adf.sh --project .
  deploy:
    needs: gate            # el deploy no corre si el gate falla
    if: github.ref == 'refs/heads/main'
    runs-on: ubuntu-latest
    steps:
      - run: echo "desplegar aquí"
```

## Azure Pipelines

```yaml
trigger: [main]
stages:
  - stage: Gate
    jobs:
      - job: calidad
        pool: { vmImage: ubuntu-latest }
        steps:
          - checkout: self
            fetchDepth: 0
          - script: git clone --depth 1 --branch v1.1.0 https://github.com/2dcarrascocid/dev-tools.git tools/dev-toolkit
            displayName: toolkit
          - script: npm ci && npm test
            displayName: pruebas
          - script: npm audit --audit-level=high
            displayName: dependencias
          - script: bash tools/dev-toolkit/skills/adf_gate/adf_gate.sh --full --checks secrets --no-write .
            displayName: secretos
          - script: bash tools/dev-toolkit/setup/check-adf.sh --project .
            displayName: check-adf
  - stage: Deploy
    dependsOn: Gate        # sin condition: always() ni succeededOrFailed()
    condition: succeeded()
    jobs:
      - job: deploy
        steps:
          - script: echo "desplegar aquí"
```

## Otra plataforma

Los cinco pasos son comandos de shell: se traducen a GitLab, Bitbucket o Jenkins. Lo que importa es
que (a) el deploy dependa del gate y (b) ningún paso tenga `|| true`, `allow_failure` ni equivalente.

## Topología B

La raíz no es un repo: corre el gate **en cada repo hijo** (`.adf/` vive dentro de cada uno).
