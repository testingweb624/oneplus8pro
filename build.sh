
#!/usr/bin/env bash

set -Eeuo pipefail

# ============================================================
# OnePlus 8 Pro - LineageOS 24.0 Kernel Build
# Clang + KernelSU-Next LEGACY + Custom Patches
# ============================================================

VERSION="${VERSION:-}"

# ------------------------------------------------------------
# 1. Validate requirements
# ------------------------------------------------------------

if [[ -z "$VERSION" ]]; then
    echo "ERROR: VERSION is not set."
    exit 1
fi

if [[ ! -f sources.yaml ]]; then
    echo "ERROR: sources.yaml not found."
    exit 1
fi

for tool in python jq base64; do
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
# 2. Parse YAML
# ------------------------------------------------------------

echo "[1/7] Parsing sources.yaml..."

JSON=$(python -c '
import sys
import yaml
import json

with open("sources.yaml", "r") as f:
    data = yaml.safe_load(f)

if not isinstance(data, dict):
    raise ValueError("YAML root must be a dictionary")

json.dump(data, sys.stdout)
') || {
    echo "ERROR: YAML parsing failed."
    exit 1
}

# ------------------------------------------------------------
# 3. Validate configuration
# ------------------------------------------------------------

if ! jq -e --arg version "$VERSION" '
    (.[$version] | type == "object") and
    (.[$version].config | type == "array" and length > 0) and
    (.[$version].build | type == "array" and length > 0) and
    all(.[$version].config[]; type == "string") and
    all(.[$version].build[]; type == "string") and
    (.KernelSU.version["stable-pin"] | type == "array" and length > 0) and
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

    echo "ERROR: Invalid configuration."

    echo "Available versions:"
    jq -r 'keys[]' <<< "$JSON"

    exit 1
fi

# ------------------------------------------------------------
# 4. Execute YAML commands safely
# ------------------------------------------------------------

run_commands() {

    local section="$1"
    local filter="$2"

    echo ""
    echo "================================================"
    echo "$section"
    echo "================================================"

    local encoded
    local command

    while IFS= read -r encoded; do

        [[ -z "$encoded" ]] && continue

        # Decode Base64 to preserve multiline YAML commands.
        command=$(printf '%s' "$encoded" | base64 --decode)

        [[ -z "$command" ]] && continue

        echo ""
        echo -e "\033[32m+ $command\033[0m"

        # Execute in the current shell.
        # Exported variables persist between commands.
        eval "$command"

        echo "Command completed."

    done < <(
        jq -r --arg version "$VERSION" \
        "$filter | .[] | @base64" <<< "$JSON"
    )
}

# ------------------------------------------------------------
# 5. Clone Clang
# ------------------------------------------------------------

run_commands \
    "CLANG TOOLCHAIN" \
    '.[$version].clang // []'

if [[ ! -x clang/bin/clang ]]; then
    echo "ERROR: Clang compiler not found at clang/bin/clang"
    exit 1
fi

echo "Clang compiler:"
clang/bin/clang --version

# ------------------------------------------------------------
# 6. Apply KernelSU-Next LEGACY
# ------------------------------------------------------------

run_commands \
    "KERNELSU-NEXT LEGACY INSTALLATION" \
    '.KernelSU.version["stable-pin"]'

echo ""
echo "KernelSU legacy setup command completed."

# ------------------------------------------------------------
# 7. Kernel configuration and compilation
# ------------------------------------------------------------

run_commands \
    "KERNEL CONFIGURATION" \
    '.[$version].config'

run_commands \
    "KERNEL COMPILATION" \
    '.[$version].build'

# ------------------------------------------------------------
# 8. Verify kernel output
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
            echo "[OK] $target"
            ls -lh "$target"
        else
            echo "[MISSING] $target"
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
echo " KERNEL BUILD COMPLETED SUCCESSFULLY"
echo "================================================"
