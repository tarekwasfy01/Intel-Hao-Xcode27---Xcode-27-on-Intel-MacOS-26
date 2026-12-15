#!/bin/bash
# Select the interpreter next to the signed installer payload, independent of PATH.
# Privileged helpers may import modules from a user-owned extracted payload.
# Never leave root-owned __pycache__ files that prevent a later resume.
export PYTHONDONTWRITEBYTECODE=1
installer_script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
installer_python_bin="$installer_script_dir/../runtime/python/bin/python3"
if [[ -x "$installer_python_bin" ]]; then
    unset PYTHONHOME PYTHONPATH
    export PATH="$(dirname "$installer_python_bin"):$PATH"
    export PYTHONNOUSERSITE=1 PYTHONDONTWRITEBYTECODE=1
    export INTEL_HAO_TRANSLATION_PYTHON="$installer_python_bin"
else
    installer_python_bin=/usr/bin/python3
fi

installer_python() {
    "$installer_python_bin" "$@"
}
