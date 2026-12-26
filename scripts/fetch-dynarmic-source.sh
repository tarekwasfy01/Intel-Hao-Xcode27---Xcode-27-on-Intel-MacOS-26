#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
dest=${DYNARMIC_SOURCE:-"$root/.work/dynarmic-port"}
revision=a46601580d5512d324104f985b5f0209dc980ddc
if [[ ! -e "$dest/.git" ]]; then
  git clone https://github.com/azahar-emu/dynarmic.git "$dest"
fi
actual=$(git -C "$dest" rev-parse HEAD)
if [[ "$actual" != "$revision" ]]; then
  echo "Existing checkout differs from pinned revision; use a separate DYNARMIC_SOURCE directory." >&2
  exit 65
fi
git -C "$dest" submodule update --init --recursive
