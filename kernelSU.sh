#!/usr/bin/env bash
set -Eeuo pipefail

# ==========================================================
# KernelSU-Next + SUSFS setup for Linux 4.19
# ==========================================================

KERNEL_ROOT="$(pwd -P)"

KSU_SETUP_URL="https://raw.githubusercontent.com/KernelSU-Next/KernelSU-Next/next/kernel/setup.sh"
SUSFS_REPO="https://gitlab.com/simonpunk/susfs4ksu.git"
SUSFS_BRANCH="kernel-4.19"

KSU_DIR="$KERNEL_ROOT/KernelSU-Next"
SUSFS_DIR="$KERNEL_ROOT/susfs4ksu"

KERNEL_PATCH="$SUSFS_DIR/kernel_patches/50_add_susfs_in_kernel-4.19.patch"
KSU_PATCH="$SUSFS_DIR/kernel_patches/KernelSU/10_enable_susfs_for_ksu.patch"

KERNEL_DEFCONFIG="${KERNEL_DEFCONFIG:-}"

# ==========================================================
# FUNCTIONS
# ==========================================================

error() {
    echo
    echo "[ERROR] $1" >&2
    exit 1
}

info() {
    echo
    echo "[+] $1"
}

apply_patch_once() {
    local patch_file="$1"
    local target_dir="$2"
    local patch_name="$3"

    [[ -f "$patch_file" ]] || error "Patch not found: $patch_file"
    [[ -d "$target_dir" ]] || error "Target directory not found: $target_dir"

    info "Checking $patch_name..."

    # Check whether the patch can be applied normally.
    if patch --dry-run --batch -p1 -d "$target_dir" \
        < "$patch_file" >/dev/null 2>&1; then

        info "Applying $patch_name..."

        patch --batch --forward -p1 -d "$target_dir" \
            < "$patch_file" || error "Failed to apply $patch_name"

        echo "[+] $patch_name applied successfully."

    # Check whether the patch was already applied.
    elif patch --dry-run --batch --reverse -p1 -d "$target_dir" \
        < "$patch_file" >/dev/null 2>&1; then

        echo "[+] $patch_name is already applied. Skipping."

    else
        error "$patch_name cannot be applied cleanly.
Check whether your KernelSU-Next version is compatible with this SUSFS patch."
    fi
}

# ==========================================================
# CHECK REQUIREMENTS
# ==========================================================

echo "=============================================="
echo "       KernelSU-Next + SUSFS Setup"
echo "=============================================="

[[ -f "$KERNEL_ROOT/Makefile" ]] ||
    error "Run this script from the kernel source root."

[[ -d "$KERNEL_ROOT/drivers" ]] ||
    error "Kernel drivers directory not found."

command -v curl >/dev/null 2>&1 ||
    error "curl is required."

command -v git >/dev/null 2>&1 ||
    error "git is required."

command -v patch >/dev/null 2>&1 ||
    error "patch is required."

# ==========================================================
# 1. INSTALL KERNELSU-NEXT LEGACY
# ==========================================================

info "[1/6] Installing KernelSU-Next Legacy..."

curl -LSs "$KSU_SETUP_URL" | bash -s legacy

# ==========================================================
# 2. VERIFY KERNELSU DIRECTORY
# ==========================================================

info "[2/6] Checking KernelSU-Next directories..."

[[ -d "$KSU_DIR/.git" ]] ||
    error "KernelSU-Next repository was not created at:
$KSU_DIR"

[[ -d "$KSU_DIR/kernel" ]] ||
    error "KernelSU-Next kernel source directory is missing:
$KSU_DIR/kernel"

echo "KernelSU repository: $KSU_DIR"
echo "KernelSU source:     $KSU_DIR/kernel"

# ==========================================================
# 3. DOWNLOAD SUSFS
# ==========================================================

info "[3/6] Downloading SUSFS..."

if [[ -d "$SUSFS_DIR/.git" ]]; then
    echo "[+] SUSFS repository already exists."

    git -C "$SUSFS_DIR" fetch --depth=1 origin "$SUSFS_BRANCH"

    git -C "$SUSFS_DIR" checkout -B "$SUSFS_BRANCH" \
        FETCH_HEAD
else
    git clone --depth=1 --branch "$SUSFS_BRANCH" \
        "$SUSFS_REPO" "$SUSFS_DIR"
fi

[[ -d "$SUSFS_DIR/kernel_patches" ]] ||
    error "SUSFS kernel_patches directory not found."

# ==========================================================
# 4. COPY SUSFS KERNEL SOURCE FILES
# ==========================================================

info "[4/6] Copying SUSFS source files..."

[[ -f "$SUSFS_DIR/kernel_patches/fs/susfs.c" ]] ||
    error "susfs.c not found."

[[ -f "$SUSFS_DIR/kernel_patches/include/linux/susfs.h" ]] ||
    error "susfs.h not found."

cp -f "$SUSFS_DIR/kernel_patches/fs/susfs.c" \
    "$KERNEL_ROOT/fs/susfs.c"

cp -f "$SUSFS_DIR/kernel_patches/include/linux/susfs.h" \
    "$KERNEL_ROOT/include/linux/susfs.h"

echo "[+] Copied fs/susfs.c"
echo "[+] Copied include/linux/susfs.h"

# ==========================================================
# 5. APPLY KERNELSU SUSFS PATCH
# ==========================================================

info "[5/6] Applying KernelSU SUSFS patch..."

[[ -f "$KSU_PATCH" ]] ||
    error "KernelSU SUSFS patch not found:
$KSU_PATCH"

# IMPORTANT:
# This patch contains paths beginning with kernel/
# Therefore, apply it from the KernelSU-Next repository root.

apply_patch_once \
    "$KSU_PATCH" \
    "$KSU_DIR" \
    "KernelSU SUSFS patch"

# ==========================================================
# 6. APPLY LINUX KERNEL SUSFS PATCH
# ==========================================================

info "[6/6] Applying Linux kernel SUSFS patch..."

[[ -f "$KERNEL_PATCH" ]] ||
    error "Linux 4.19 SUSFS patch not found:
$KERNEL_PATCH"

apply_patch_once \
    "$KERNEL_PATCH" \
    "$KERNEL_ROOT" \
    "Linux 4.19 SUSFS patch"

# ==========================================================
# KPROBES COMPATIBILITY CHANGE
# ==========================================================

info "Applying SUSFS KPROBES compatibility change..."

find "$KSU_DIR" -type f \
    \( -name "*.c" -o -name "*.h" \) -print0 |
while IFS= read -r -d '' file; do
    if grep -qE '^#ifdef CONFIG_KPROBES' "$file"; then
        sed -i \
            's/^#ifdef CONFIG_KPROBES/#if defined(CONFIG_KPROBES) \&\& 0/' \
            "$file"

        echo "[+] Updated: ${file#"$KERNEL_ROOT"/}"
    fi
done

# ==========================================================
# ENABLE KERNELSU + SUSFS CONFIGURATION
# ==========================================================

if [[ -n "$KERNEL_DEFCONFIG" ]]; then

    DEFCONFIG_PATH="$KERNEL_ROOT/$KERNEL_DEFCONFIG"

    [[ -f "$DEFCONFIG_PATH" ]] ||
        error "Defconfig not found: $DEFCONFIG_PATH"

    info "Enabling KernelSU and SUSFS in defconfig..."

    enable_config() {
        local option="$1"

        sed -i \
            -e "/^${option}=.*/d" \
            -e "/^# ${option} is not set$/d" \
            "$DEFCONFIG_PATH"

        echo "${option}=y" >> "$DEFCONFIG_PATH"
    }

    enable_config "CONFIG_KSU"
    enable_config "CONFIG_KSU_SUSFS"
    enable_config "CONFIG_KSU_SUSFS_HAS_MAGIC_MOUNT"

    echo "[+] Updated: $KERNEL_DEFCONFIG"

else
    echo
    echo "[!] KERNEL_DEFCONFIG was not provided."
    echo "[!] Enable the following options in your defconfig:"
    echo "    CONFIG_KSU=y"
    echo "    CONFIG_KSU_SUSFS=y"
    echo "    CONFIG_KSU_SUSFS_HAS_MAGIC_MOUNT=y"
fi

# ==========================================================
# FINAL CHECK
# ==========================================================

echo
echo "=============================================="
echo "       KernelSU-Next + SUSFS Setup Complete"
echo "=============================================="

echo "Kernel root:       $KERNEL_ROOT"
echo "KernelSU root:     $KSU_DIR"
echo "KernelSU source:   $KSU_DIR/kernel"
echo "SUSFS source:      $SUSFS_DIR"

echo
echo "KernelSU and SUSFS patches have been processed."
echo "=============================================="
