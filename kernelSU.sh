#!/usr/bin/env bash
set -Eeuo pipefail

# ==========================================================
# KernelSU-Next + SUSFS AUTOMATIC INTEGRATION
#
# Device       : OnePlus 8 Pro
# Architecture : ARM64
# Kernel       : Linux 4.19
# KernelSU     : KernelSU-Next LEGACY
# SUSFS        : kernel-4.19
#
# Optional environment variables:
# KERNEL_DEFCONFIG=arch/arm64/configs/op_defconfig
# ==========================================================

readonly KSU_SETUP_URL="https://raw.githubusercontent.com/KernelSU-Next/KernelSU-Next/next/kernel/setup.sh"
readonly SUSFS_REPO="https://gitlab.com/simonpunk/susfs4ksu.git"
readonly SUSFS_BRANCH="kernel-4.19"

KERNEL_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KERNEL_DEFCONFIG="${KERNEL_DEFCONFIG:-}"

TEMP_DIR=""

# ==========================================================
# FUNCTIONS
# ==========================================================

log() {
    printf '\n'
    printf '%s\n' "=================================================="
    printf ' %s\n' "$1"
    printf '%s\n' "=================================================="
}

die() {
    printf '\nERROR: %s\n' "$1" >&2
    exit 1
}

cleanup() {
    if [[ -n "$TEMP_DIR" && -d "$TEMP_DIR" ]]; then
        rm -rf "$TEMP_DIR"
    fi
}

trap cleanup EXIT

require_command() {
    command -v "$1" >/dev/null 2>&1 ||
        die "Required command not found: $1"
}

# Apply patch only if it is not already applied.
apply_patch_safely() {
    local patch_file="$1"
    local target_dir="$2"
    local description="$3"

    log "$description"

    if patch --dry-run --batch -R -p1 \
        -d "$target_dir" < "$patch_file" >/dev/null 2>&1; then

        echo "Patch already applied. Skipping."
        return 0
    fi

    if ! patch --dry-run --batch -p1 \
        -d "$target_dir" < "$patch_file"; then

        die "Patch is incompatible: $patch_file"
    fi

    patch --batch --forward -p1 \
        -d "$target_dir" < "$patch_file" ||
        die "Failed to apply: $patch_file"

    echo "Patch applied successfully."
}

# Remove duplicate or disabled entries, then enable options.
enable_config_option() {
    local config_file="$1"
    local option="$2"

    touch "$config_file"

    sed -i \
        -e "/^${option}=.*/d" \
        -e "/^# ${option} is not set$/d" \
        "$config_file"

    printf '%s=y\n' "$option" >> "$config_file"

    echo "Enabled: ${option}=y"
}

# ==========================================================
# INITIAL CHECKS
# ==========================================================

log "INITIAL CHECKS"

require_command curl
require_command git
require_command patch
require_command sed
require_command find

cd "$KERNEL_ROOT"

echo "Kernel source: $KERNEL_ROOT"

[[ -d "$KERNEL_ROOT/fs" ]] ||
    die "Invalid kernel source: fs directory missing."

[[ -d "$KERNEL_ROOT/include/linux" ]] ||
    die "Invalid kernel source: include/linux missing."

[[ -d "$KERNEL_ROOT/arch/arm64/configs" ]] ||
    die "ARM64 kernel configuration directory missing."

# ==========================================================
# STEP 1: INSTALL KERNELSU-NEXT
# ==========================================================

log "INSTALLING KERNELSU-NEXT LEGACY"

curl -fLSs "$KSU_SETUP_URL" | bash -s legacy

echo "KernelSU-Next installation completed."

# ==========================================================
# STEP 2: LOCATE KERNELSU
# ==========================================================

log "LOCATING KERNELSU"

KSU_DIR=""

for candidate in \
    "$KERNEL_ROOT/KernelSU" \
    "$KERNEL_ROOT/drivers/kernelsu" \
    "$KERNEL_ROOT/drivers/KernelSU"
do
    if [[ -d "$candidate" ]]; then
        KSU_DIR="$candidate"
        break
    fi
done

if [[ -z "$KSU_DIR" ]]; then
    while IFS= read -r candidate; do
        if [[ -f "$candidate/kernel/Kconfig" ]]; then
            KSU_DIR="${candidate%/kernel}"
            break
        fi
    done < <(
        find "$KERNEL_ROOT" \
            -maxdepth 5 \
            -type f \
            -path '*/kernel/Kconfig' \
            -not -path '*/.git/*'
    )
fi

[[ -n "$KSU_DIR" ]] ||
    die "Cannot locate installed KernelSU source."

echo "KernelSU directory: $KSU_DIR"

# ==========================================================
# STEP 3: DOWNLOAD SUSFS
# ==========================================================

log "DOWNLOADING SUSFS"

TEMP_DIR="$(mktemp -d)"

git clone \
    --depth=1 \
    --single-branch \
    --branch "$SUSFS_BRANCH" \
    "$SUSFS_REPO" \
    "$TEMP_DIR/susfs4ksu"

SUSFS_DIR="$TEMP_DIR/susfs4ksu"
PATCH_DIR="$SUSFS_DIR/kernel_patches"

echo "SUSFS branch: $SUSFS_BRANCH"
git -C "$SUSFS_DIR" log -1 --oneline

# ==========================================================
# STEP 4: VALIDATE SUSFS FILES
# ==========================================================

log "VALIDATING SUSFS FILES"

KERNEL_PATCH="$PATCH_DIR/50_add_susfs_in_kernel-4.19.patch"
KSU_PATCH="$PATCH_DIR/KernelSU/10_enable_susfs_for_ksu.patch"

SUSFS_C="$PATCH_DIR/fs/susfs.c"
SUSFS_H="$PATCH_DIR/include/linux/susfs.h"

[[ -f "$KERNEL_PATCH" ]] ||
    die "Linux 4.19 SUSFS patch not found."

[[ -f "$KSU_PATCH" ]] ||
    die "KernelSU SUSFS patch not found."

[[ -f "$SUSFS_C" ]] ||
    die "SUSFS source file not found: susfs.c"

[[ -f "$SUSFS_H" ]] ||
    die "SUSFS header not found: susfs.h"

# ==========================================================
# STEP 5: COPY SUSFS SOURCE FILES
# ==========================================================

log "COPYING SUSFS SOURCE FILES"

install -m 0644 "$SUSFS_C" "$KERNEL_ROOT/fs/susfs.c"
install -m 0644 "$SUSFS_H" "$KERNEL_ROOT/include/linux/susfs.h"

echo "SUSFS source files copied."

# ==========================================================
# STEP 6: APPLY KERNELSU PATCH
# ==========================================================

apply_patch_safely \
    "$KSU_PATCH" \
    "$KSU_DIR" \
    "APPLYING KERNELSU SUSFS PATCH"

# ==========================================================
# STEP 7: APPLY LINUX 4.19 PATCH
# ==========================================================

apply_patch_safely \
    "$KERNEL_PATCH" \
    "$KERNEL_ROOT" \
    "APPLYING LINUX 4.19 SUSFS PATCH"

# ==========================================================
# STEP 8: LOCATE DEFCONFIG
# ==========================================================

log "LOCATING KERNEL DEFCONFIG"

if [[ -n "$KERNEL_DEFCONFIG" ]]; then

    if [[ ! -f "$KERNEL_DEFCONFIG" ]]; then
        die "Specified KERNEL_DEFCONFIG does not exist: $KERNEL_DEFCONFIG"
    fi

else

    declare -a DEFCONFIG_CANDIDATES=()

    for candidate in \
        "$KERNEL_ROOT/arch/arm64/configs/op_defconfig" \
        "$KERNEL_ROOT/arch/arm64/configs/konaconfig"
    do
        [[ -f "$candidate" ]] &&
            DEFCONFIG_CANDIDATES+=("$candidate")
    done

    if [[ ${#DEFCONFIG_CANDIDATES[@]} -eq 0 ]]; then
        while IFS= read -r candidate; do
            DEFCONFIG_CANDIDATES+=("$candidate")
        done < <(
            find "$KERNEL_ROOT/arch/arm64/configs" \
                -type f \
                \( -iname '*op*defconfig' -o -iname '*kona*defconfig' \) \
                | sort
        )
    fi

    if [[ ${#DEFCONFIG_CANDIDATES[@]} -ne 1 ]]; then
        printf '\nFound %s possible defconfigs:\n' \
            "${#DEFCONFIG_CANDIDATES[@]}"

        printf '  %s\n' "${DEFCONFIG_CANDIDATES[@]}"

        die "Set KERNEL_DEFCONFIG to your actual build defconfig."
    fi

    KERNEL_DEFCONFIG="${DEFCONFIG_CANDIDATES[0]}"
fi

echo "Using defconfig: $KERNEL_DEFCONFIG"

# ==========================================================
# STEP 9: AUTOMATICALLY ENABLE SUSFS CONFIGURATION
# ==========================================================

log "ENABLING SUSFS CONFIGURATION"

enable_config_option "$KERNEL_DEFCONFIG" "CONFIG_KSU"
enable_config_option "$KERNEL_DEFCONFIG" "CONFIG_KSU_SUSFS"
enable_config_option "$KERNEL_DEFCONFIG" "CONFIG_KSU_SUSFS_HAS_MAGIC_MOUNT"

# ==========================================================
# STEP 10: VERIFY CONFIGURATION ENTRIES
# ==========================================================

log "VERIFYING DEFCONFIG"

for option in \
    CONFIG_KSU \
    CONFIG_KSU_SUSFS \
    CONFIG_KSU_SUSFS_HAS_MAGIC_MOUNT
do
    grep -qx "${option}=y" "$KERNEL_DEFCONFIG" ||
        die "Configuration missing: $option"
done

echo "All requested options are present."

# ==========================================================
# STEP 11: FINAL SOURCE VERIFICATION
# ==========================================================

log "FINAL SOURCE VERIFICATION"

[[ -s "$KERNEL_ROOT/fs/susfs.c" ]] ||
    die "Missing fs/susfs.c"

[[ -s "$KERNEL_ROOT/include/linux/susfs.h" ]] ||
    die "Missing include/linux/susfs.h"

grep -Rqs 'KSU_SUSFS' "$KSU_DIR/kernel" ||
    die "KernelSU SUSFS Kconfig integration not found."

# ==========================================================
# COMPLETE
# ==========================================================

log "KERNELSU + SUSFS INTEGRATION COMPLETED"

echo "KernelSU       : KernelSU-Next LEGACY"
echo "SUSFS          : $SUSFS_BRANCH"
echo "Defconfig      : $KERNEL_DEFCONFIG"
echo
echo "Enabled configuration:"
echo "CONFIG_KSU=y"
echo "CONFIG_KSU_SUSFS=y"
echo "CONFIG_KSU_SUSFS_HAS_MAGIC_MOUNT=y"
echo
echo "IMPORTANT:"
echo "Run your normal kernel defconfig and build process."
echo "Verify the final generated out/.config before compiling."
echo
echo "SUSFS integration script finished successfully."
