#!/bin/bash
# Shared by the build wrapper and the explicit cache prewarmer.
hao_actool_tag_key() {
    local catalog="$1"
    [[ -d "$catalog" ]] || return 1
    {
        /usr/bin/find "$catalog" -type f -exec /usr/bin/shasum -a 256 {} + | LC_ALL=C /usr/bin/sort
        printf '%s\n' "${INTEL_HAO_NATIVE_ACTOOL:-}" "${@:2}"
    } | /usr/bin/shasum -a 256 | /usr/bin/awk '{print $1}'
}
