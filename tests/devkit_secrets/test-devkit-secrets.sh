#!/usr/bin/env bash
# Pruebas de `devkit secrets` (unittest, con un op simulado: no requiere cuenta).
ROOT=$(cd "$(dirname "$0")/../.." && pwd -P)
for py in python3 python "py -3"; do
  if $py -c 'import sys; sys.exit(0 if sys.version_info >= (3, 9) else 1)' >/dev/null 2>&1; then
    exec $py -B -m unittest discover -s "$ROOT/tests/devkit_secrets" -v
  fi
done
echo "FAIL  se necesita Python 3.9 o posterior"
exit 1
