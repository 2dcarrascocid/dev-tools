"""gitleaks simulado: marca las líneas que contienen FAKE-LEAK."""
import json
import os
import subprocess
import sys

MARK = "FAKE-LEAK"


def main(argv):
    if argv == ["version"]:
        print(os.environ.get("FAKE_GITLEAKS_VERSION", "8.24.0"))
        return 0
    if os.environ.get("FAKE_GITLEAKS_FAIL"):
        return 1
    report = argv[argv.index("--report-path") + 1]
    code = int(argv[argv.index("--exit-code") + 1])
    found = []
    if argv[0] == "dir":
        for folder, _dirs, files in os.walk("."):
            for name in files:
                path = os.path.relpath(os.path.join(folder, name))
                with open(path, encoding="utf-8", errors="replace") as handle:
                    found += [{"File": path, "StartLine": n, "RuleID": "fake-rule"}
                              for n, line in enumerate(handle, 1) if MARK in line]
    else:
        args = ["git", "diff", "--cached", "-U0"] if "--staged" in argv else ["git", "log", "-p", "-U0", "--all"]
        out = subprocess.run(args, stdout=subprocess.PIPE, check=True).stdout.decode("utf-8", "replace")
        path = "?"
        for line in out.splitlines():
            if line.startswith("+++ "):
                path = line[6:]
            elif line.startswith("+") and MARK in line:
                found.append({"File": path, "StartLine": 1, "RuleID": "fake-rule"})
    with open(report, "w", encoding="utf-8") as handle:
        json.dump(found, handle)
    return code if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
