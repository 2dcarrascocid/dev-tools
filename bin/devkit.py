"""Punto de entrada de devkit. Se ejecuta con `python -I -B` desde bin/devkit o bin/devkit.cmd."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.realpath(__file__))))

from devkit.secrets.cli import main  # noqa: E402

sys.exit(main(sys.argv[1:]))
