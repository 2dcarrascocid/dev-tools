# Verificar `devkit secrets` en cada sistema

Linux está probado en contenedor (Python 3.9, gitleaks 8.30.1, `dash`, `mawk`)
con un `op` simulado. Esta guía es para comprobar Mac y Windows, y para probar
contra 1Password real en cualquiera de los tres.

## 1. Instalar

| | Mac | Windows | Linux |
|---|---|---|---|
| 1Password CLI | `brew install 1password-cli` | `winget install -e --id AgileBits.1Password.CLI` | [paquete oficial](https://developer.1password.com/docs/cli/get-started) |
| gitleaks >= 8.19 | `brew install gitleaks` | `winget install -e --id Gitleaks.Gitleaks` | [releases](https://github.com/gitleaks/gitleaks/releases) |
| Python >= 3.9 | ya viene | `winget install -e --id Python.Python.3.12` | gestor de paquetes |

En la app de 1Password: Ajustes → Desarrollador → "Integrar con 1Password CLI".
En WSL esa integración no sirve para el `op` de Linux.

## 2. Pruebas automáticas (sin cuenta)

```bash
bash tests/devkit_secrets/test-devkit-secrets.sh      # Mac, Linux, Git Bash
```
```powershell
python -B -m unittest discover -s tests/devkit_secrets -v   # PowerShell
```

Con gitleaks instalado, la prueba `RealGitleaksTest` no debe aparecer como
omitida. En Windows se omiten las pruebas "sin gitleaks" (usan un PATH de `sh`).

## 3. Prueba manual con 1Password real

1. Crea una bóveda de prueba `acme-demo-dev` con un elemento `db` que tenga un
   campo `url` con un valor inventado.
2. En una carpeta nueva: `git init`, luego `devkit secrets init` (usa la ruta
   completa a `bin/devkit`, o a `bin\devkit.cmd` en PowerShell) con la variable
   `DEMO_DB_URL`.
3. Comprueba, en este orden:

| Comando | Debe pasar |
|---|---|
| `devkit secrets whoami` | muestra tu cuenta; no pide nada más que autorizar |
| `devkit secrets doctor` | todo OK salvo el aviso de `DEVKIT_CONTEXT` |
| `devkit secrets run -- python -c "import os; print('DEMO_DB_URL' in os.environ)"` | imprime `True` |
| `devkit secrets run -- python -c "import os; print(os.environ['DEMO_DB_URL'])"` | imprime el valor **enmascarado** |
| `DEVKIT_CONTEXT=otro-contexto-prod devkit secrets doctor` | ERROR, sin consultar 1Password |
| `devkit secrets hooks install`, crear `.env`, `git add -f .env`, `git commit` | commit bloqueado |

En PowerShell: `$Env:DEVKIT_CONTEXT = "otro-contexto-prod"`.

4. Con una *service account* limitada a esa bóveda
   (`OP_SERVICE_ACCOUNT_TOKEN`): `doctor` debe decir `service account`.
   Este modo aún no está probado contra 1Password real.

## 4. Puntos a mirar en Windows

- `devkit.cmd` encuentra Python (`py -3` o `python`).
- `run -- npm --version` funciona (los `.cmd` como `npm` los resuelve `op`).
- El pre-commit corre desde Git Bash, PowerShell y tu editor.

## 5. Clientes git gráficos

El hook usa el `PATH` de quien lanza el commit. Si un editor no ve gitleaks, el
commit pasa con un AVISO y sin escaneo de contenido; los `.env` y las
plantillas se bloquean igual. Compruébalo una vez desde tu editor.
