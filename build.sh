
#!/usr/bin/env bash

set -eo pipefail

# ============================================================
# LineageOS Kernel Build Script
# Supports sources.yaml configuration
# ============================================================

VERSION="${VERSION:-}"

# ------------------------------------------------------------
# 1. Validate environment
# ------------------------------------------------------------

if [[ -z "$VERSION" ]]; then
    echo "ERROR: VERSION environment variable is not set."
    exit 1
fi

if [[ ! -f sources.yaml ]]; then
    echo "ERROR: sources.yaml not found in $(pwd)"
    exit 1
fi

echo "================================================"
echo "        KERNEL BUILD SYSTEM"
echo "================================================"
echo "Version : $VERSION"
echo "Directory: $(pwd)"
echo "================================================"

# ------------------------------------------------------------
# 2. Convert YAML to JSON
# ------------------------------------------------------------

echo "[1/7] Parsing sources.yaml..."

if ! JSON=$(python -c '
import sys
import yaml
import json

with open("sources.yaml", "r") as f:
    data = yaml.safe_load(f)

if not isinstance(data, dict):
    raise ValueError("YAML root must be a dictionary")

json.dump(data, sys.stdout)
'); then
    echo "ERROR: Failed to parse sources.yaml"
    exit 1
fi

# ------------------------------------------------------------
# 3. Validate selected version
# ------------------------------------------------------------

if ! jq -e --arg version "$VERSION" '
    (.[$version] | type == "object") and
    (.[$version].config | type == "array" and length > 0) and
    (.[$version].build | type == "array" and length > 0) and
    all(.[$version].config[]; type == "string") and
    all(.[$version].build[]; type == "string") and
    (
        .[$version].clang == null or
        (
            .[$version].clang |
            type == "array" and
            all(.[]; type == "string")
        )
    ) and
    (
        .[$version].target == null or
        (
            .[$version].target |
            type == "array" and
            all(.[]; type == "string")
        )
    )
' <<< "$JSON" >/dev/null; then

    echo "ERROR: Invalid configuration for $VERSION"
    echo ""
    echo "Available versions:"
    jq -r 'keys[]' <<< "$JSON"
    echo ""
    echo "Required sections: config and build"
    exit 1
fi

# ------------------------------------------------------------
# 4. Extract configuration arrays
# ------------------------------------------------------------

mapfile -t CLANG_COMMANDS < <(
    jq -r --arg version "$VERSION" \
    '.[$version].clang[]?' <<< "$JSON"
)

mapfile -t CONFIG_COMMANDS < <(
    jq -r --arg version "$VERSION" \
    '.[$version].config[]' <<< "$JSON"
)

mapfile -t BUILD_COMMANDS < <(
    jq -r --arg version "$VERSION" \
    '.[$version].build[]' <<< "$JSON"
)

mapfile -t TARGET_FILES < <(
    jq -r --arg version "$VERSION" \
    '.[$version].target[]?' <<< "$JSON"
)

# ------------------------------------------------------------
# 5. Command execution function
# ------------------------------------------------------------

run_commands() {
    local section="$1"
    shift

    local commands=("$@")

    echo ""
    echo "================================================"
    echo "$section"
    echo "================================================"

    for command in "${commands[@]}"; do

        [[ -z "$command" ]] && continue

        echo ""
        echo -e "\033[32m+ $command\033[0m"

        # Execute in the CURRENT shell.
        # Environment variables remain available
        # to subsequent commands.

        eval "$command"

        echo "Command completed."
    done
}

# ------------------------------------------------------------
# 6. Execute toolchain, configuration and build
# ------------------------------------------------------------

# Export ordinary shell assignments as well.
# This also makes CC=clang available to child processes.

set -a

# Clone or prepare Clang
if (( ${#CLANG_COMMANDS[@]} > 0 )); then
    run_commands "CLANG TOOLCHAIN" "${CLANG_COMMANDS[@]}"
fi

# Configure kernel
run_commands "KERNEL CONFIGURATION" "${CONFIG_COMMANDS[@]}"

# Compile kernel
run_commands "KERNEL BUILD" "${BUILD_COMMANDS[@]}"

set +a

# ------------------------------------------------------------
# 7. Validate build output
# ------------------------------------------------------------

echo ""
echo "================================================"
echo "VERIFYING BUILD OUTPUT"
echo "================================================"

if (( ${#TARGET_FILES[@]} > 0 )); then

    BUILD_FAILED=0

    for target in "${TARGET_FILES[@]}"; do

        if [[ -f "$target" ]]; then
            echo -e "\033[32m[OK] $target\033[0m"
            ls -lh "$target"
        else
            echo -e "\033[31m[MISSING] $target\033[0m"
            BUILD_FAILED=1
        fi

    done

    if (( BUILD_FAILED != 0 )); then
        echo ""
        echo "ERROR: One or more kernel output files are missing."
        exit 1
    fi

else
    echo "No target files configured. Skipping output validation."
fi

# ------------------------------------------------------------
# SUCCESS
# ------------------------------------------------------------

echo ""
echo "================================================"
echo -e "\033[32mKERNEL BUILD COMPLETED SUCCESSFULLY\033[0m"
echo "================================================"
