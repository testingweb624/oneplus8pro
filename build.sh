
#!/usr/bin/env bash

set -Eeuo pipefail

# ============================================================
# ONEPLUS 8 PRO - LINEAGEOS 24.0 KERNEL BUILD
# Clang + KernelSU-Next LEGACY + Custom Patches
# ============================================================

VERSION="${VERSION:-}"

# ------------------------------------------------------------
# 1. VALIDATE REQUIREMENTS
# ------------------------------------------------------------

if [[ -z "$VERSION" ]]; then
    echo "ERROR: VERSION environment variable is not set."
    exit 1
fi

if [[ ! -f sources.yaml ]]; then
    echo "ERROR: sources.yaml not found."
    exit 1
fi

for tool in python jq git base64; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "ERROR: Required tool missing: $tool"
        exit 1
    fi
done

echo "================================================"
echo " ONEPLUS 8 PRO KERNEL BUILD"
echo "================================================"
echo "Version: $VERSION"
echo "Directory: $(pwd)"
echo "================================================"

# ------------------------------------------------------------
# 2. PARSE YAML
# ------------------------------------------------------------

echo "[1/9] Parsing sources.yaml..."

JSON=$(python -c '
import sys
import yaml
import json

with open("sources.yaml", "r") as f:
    data = yaml.safe_load(f)

if not isinstance(data, dict):
    raise ValueError("YAML root must be a dictionary")

json.dump(data, sys.stdout)
' < sources.yaml) || {
    echo "ERROR: Failed to parse sources.yaml."
    exit 1
}

# ------------------------------------------------------------
# 3. VALIDATE CONFIGURATION
# ------------------------------------------------------------

if ! jq -e --arg version "$VERSION" '
    (.[$version] | type == "object") and
    (.[$version].config | type == "array" and length > 0) and
    (.[$version].build | type == "array" and length > 0) and
    (.KernelSU.version["stable-pin"] |
        type == "array" and length > 0) and
    all(.[$version].config[]; type == "string") and
    all(.[$version].build[]; type == "string") and
    all(.KernelSU.version["stable-pin"][]; type == "string") and
    (
        .[$version].clang == null or
        (
            .[$version].clang |
            type == "array" and all(.[]; type == "string")
        )
    ) and
    (
        .[$version].target == null or
        (
            .[$version].target |
            type == "array" and all(.[]; type == "string")
        )
    )
' <<< "$JSON" >/dev/null; then

    echo "ERROR: Invalid configuration for $VERSION"
    echo "Available versions:"
    jq -r 'keys[]' <<< "$JSON"
    exit 1
fi

# ------------------------------------------------------------
# 4. COMMAND EXECUTION FUNCTION
# ------------------------------------------------------------

run_commands() {

    local section="$1"
    local filter="$2"

    local encoded
    local command

    echo ""
    echo "================================================"
    echo "$section"
    echo "================================================"

    while IFS= read -r encoded; do

        [[ -z "$encoded" ]] && continue

        command=$(printf '%s' "$encoded" | base64 --decode)

        [[ -z "$command" ]] && continue

        echo ""
        echo -e "\033[32m+ $command\033[0m"

        eval "$command"

        echo "Command completed."

    done < <(
        jq -r --arg version "$VERSION" \
        "$filter | .[] | @base64" <<< "$JSON"
    )
}

# ------------------------------------------------------------
# 5. CLANG TOOLCHAIN
# ------------------------------------------------------------

echo ""
echo "================================================"
echo "CLANG TOOLCHAIN"
echo "================================================"

if [[ -x clang/bin/clang ]]; then

    echo "Clang already exists. Skipping clone."

elif [[ -d clang/.git ]]; then

    echo "ERROR: Clang repository exists but compiler is missing."
    exit 1

elif [[ -e clang ]]; then

    echo "ERROR: clang directory exists but is not a valid repository."
    exit 1

else

    run_commands \
        "CLANG TOOLCHAIN CLONE" \
        '.[$version].clang // []'

fi

# Verify Clang

if [[ ! -x clang/bin/clang ]]; then
    echo "ERROR: clang/bin/clang not found."
    exit 1
fi

echo ""
echo "Clang version:"
clang/bin/clang --version

# Export Clang environment

export SUBARCH=arm64
export ARCH=arm64
export CC=clang
export CLANG_ROOT="${PWD}/clang"
export CLANG_PATH="${CLANG_ROOT}/bin"
export PATH="${CLANG_PATH}:${PATH}"
export LD_LIBRARY_PATH="${CLANG_ROOT}/lib64:${LD_LIBRARY_PATH:-}"
export CLANG_TRIPLE="aarch64-linux-gnu-"

# ------------------------------------------------------------
# 6. KERNELSU-NEXT LEGACY INSTALLATION
# ------------------------------------------------------------

echo ""
echo "================================================"
echo "KERNELSU-NEXT LEGACY INSTALLATION"
echo "================================================"

run_commands \
    "KERNELSU-NEXT LEGACY SETUP" \
    '.KernelSU.version["stable-pin"]'

echo ""
echo "KernelSU legacy setup command executed."

# ------------------------------------------------------------
# 7. KERNEL CONFIGURATION AND PATCHES
# ------------------------------------------------------------

run_commands \
    "KERNEL CONFIGURATION AND PATCHES" \
    '.[$version].config'

# ------------------------------------------------------------
# 8. KERNEL COMPILATION
# ------------------------------------------------------------

run_commands \
    "KERNEL COMPILATION" \
    '.[$version].build'

# ------------------------------------------------------------
# 9. VERIFY KERNEL OUTPUT
# ------------------------------------------------------------

echo ""
echo "================================================"
echo "VERIFYING KERNEL OUTPUT"
echo "================================================"

TARGET_COUNT=$(jq -r \
    --arg version "$VERSION" \
    '(.[$version].target // []) | length' <<< "$JSON")

if (( TARGET_COUNT == 0 )); then

    echo "WARNING: No target files configured."

else

    BUILD_FAILED=0

    while IFS= read -r target; do

        if [[ -f "$target" ]]; then

            echo -e "\033[32m[OK] $target\033[0m"
            ls -lh "$target"

        else

            echo -e "\033[31m[MISSING] $target\033[0m"
            BUILD_FAILED=1

        fi

    done < <(
        jq -r --arg version "$VERSION" \
        '.[$version].target[]?' <<< "$JSON"
    )

    if (( BUILD_FAILED != 0 )); then
        echo "ERROR: Kernel output verification failed."
        exit 1
    fi

fi

# ------------------------------------------------------------
# SUCCESS
# ------------------------------------------------------------

echo ""
echo "================================================"
echo -e "\033[32mKERNEL BUILD COMPLETED SUCCESSFULLY\033[0m"
echo "================================================"

