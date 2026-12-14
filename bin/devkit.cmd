@echo off
rem Lanzador de devkit para PowerShell y cmd: busca un Python 3.9 o posterior.
setlocal
rem Sin esto, cmd buscaria py/python primero en la carpeta actual.
set "NoDefaultCurrentDirectoryInExePath=1"
set "PY=py -3"
%PY% -c "import sys; sys.exit(0 if sys.version_info >= (3, 9) else 1)" >nul 2>&1
if errorlevel 1 set "PY=python"
%PY% -c "import sys; sys.exit(0 if sys.version_info >= (3, 9) else 1)" >nul 2>&1
if errorlevel 1 (
  echo devkit: se necesita Python 3.9 o posterior en el PATH. 1>&2
  exit /b 127
)
%PY% -I -B "%~dp0devkit.py" %*
exit /b %errorlevel%
