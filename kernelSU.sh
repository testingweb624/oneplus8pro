#!/usr/bin/env bash
set -Eeuo pipefail

readonly KSU_SETUP_URL="https://raw.githubusercontent.com/KernelSU-Next/KernelSU-Next/next/kernel/setup.sh"

printf '========================================\n'
printf '       KernelSU Legacy Setup\n'
printf '========================================\n'

command -v curl >/dev/null 2>&1 || {
    printf 'Error: curl is required.\n' >&2
    exit 1
}

curl -fLSs "$KSU_SETUP_URL" | bash -s -- legacy

printf 'KernelSU legacy setup completed successfully.\n'
