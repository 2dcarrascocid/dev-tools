"""op simulado para las pruebas: no necesita cuenta real.

Estado en el JSON de FAKE_OP_STATE; cada llamada se anota en FAKE_OP_LOG.
"""
import json
import os
import subprocess
import sys


def main(argv):
    with open(os.environ["FAKE_OP_STATE"], encoding="utf-8") as handle:
        state = json.load(handle)
    with open(os.environ["FAKE_OP_LOG"], "a", encoding="utf-8") as handle:
        handle.write(json.dumps(argv) + "\n")

    command, rest = [], []
    if "--" in argv:
        cut = argv.index("--")
        argv, command = argv[:cut], argv[cut + 1:]
    options = {}
    index = 0
    while index < len(argv):
        arg = argv[index]
        if arg in ("--account", "--format"):
            options[arg] = argv[index + 1]
            index += 2
            continue
        if arg.startswith("--env-file="):
            options["--env-file"] = arg.split("=", 1)[1]
        else:
            rest.append(arg)
        index += 1

    if not state.get("signed_in", True):
        sys.stderr.write("[ERROR] account is not signed in\n")
        return 1
    vaults = {name.lower(): items for name, items in state["vaults"].items()}

    def read(ref):
        vault, path = ref[len("op://"):].split("/", 1)
        return vaults.get(vault.lower(), {}).get(path)

    if rest == ["whoami"]:
        print(json.dumps({"url": state["url"], "email": "persona@example.com"}))
        return 0
    if rest[:2] == ["vault", "get"]:
        if rest[2].lower() not in vaults:
            return 1
        print(json.dumps({"name": rest[2]}))
        return 0
    if rest[:1] == ["read"]:
        value = read(rest[1])
        if value is None:
            sys.stderr.write("[ERROR] could not read %s\n" % rest[1])
            return 1
        print(value)
        return 0
    if rest == ["run"]:
        env = dict(os.environ)
        for name, value in os.environ.items():
            if value.startswith("op://"):
                env[name] = read(value) or ""
        with open(options["--env-file"], encoding="utf-8") as handle:
            for line in handle:
                line = line.strip()
                if not line or line.startswith("#"):
                    continue
                name, ref = line.split("=", 1)
                env[name] = read(ref.strip("\"'"))
        return subprocess.call(command, env=env)
    sys.stderr.write("fake op: comando no soportado\n")
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
