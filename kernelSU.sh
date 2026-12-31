
#!/usr/bin/env bash
set -Eeuo pipefail

readonly KSU_SETUP_URL="https://raw.githubusercontent.com/KernelSU-Next/KernelSU-Next/next/kernel/setup.sh"
readonly SUSFS_REPO="https://gitlab.com/simonpunk/susfs4ksu.git"
readonly SUSFS_BRANCH="kernel-4.19"

printf '========================================\n'
printf ' KernelSU-Next + SUSFS Setup\n'
printf '========================================\n'

# Check dependencies
for tool in curl git patch; do
    command -v "$tool" >/dev/null 2>&1 || {
        printf 'Error: %s is required.\n' "$tool" >&2
        exit 1
    }
done

KERNEL_ROOT="$(pwd)"

# Install KernelSU-Next Legacy
printf '\n[1/5] Installing KernelSU-Next Legacy...\n'

curl -LSs "$KSU_SETUP_URL" | bash -s legacy

# Locate KernelSU directory
KSU_DIR=""

for dir in KernelSU drivers/kernelsu drivers/KernelSU; do
    if [[ -f "$dir/kernel/Kconfig" ]]; then
        KSU_DIR="$KERNEL_ROOT/$dir"
        break
    fi
done

if [[ -z "$KSU_DIR" ]]; then
    printf 'Error: KernelSU directory not found.\n' >&2
    exit 1
fi

# Clone SUSFS
printf '\n[2/5] Cloning SUSFS kernel-4.19...\n'

if [[ ! -d susfs4ksu ]]; then
    git clone --depth=1 --branch "$SUSFS_BRANCH" "$SUSFS_REPO" susfs4ksu
fi

SUSFS_DIR="$KERNEL_ROOT/susfs4ksu"
PATCH_DIR="$SUSFS_DIR/kernel_patches"

# Check required files
for file in \
    "$PATCH_DIR/50_add_susfs_in_kernel-4.19.patch" \
    "$PATCH_DIR/KernelSU/10_enable_susfs_for_ksu.patch" \
    "$PATCH_DIR/fs/susfs.c" \
    "$PATCH_DIR/include/linux/susfs.h"; do

    if [[ ! -f "$file" ]]; then
        printf 'Error: Required SUSFS file missing: %s\n' "$file" >&2
        exit 1
    fi
done

# Copy SUSFS source files
printf '\n[3/5] Copying SUSFS source files...\n'

cp -n "$PATCH_DIR/fs/susfs.c" "$KERNEL_ROOT/fs/susfs.c" || true
cp -n "$PATCH_DIR/include/linux/susfs.h" "$KERNEL_ROOT/include/linux/susfs.h" || true

# Apply KernelSU SUSFS patch
printf '\n[4/5] Applying KernelSU SUSFS patch...\n'

cd "$KSU_DIR"

KSU_PATCH="$PATCH_DIR/KernelSU/10_enable_susfs_for_ksu.patch"

if patch --dry-run -p1 < "$KSU_PATCH" >/dev/null 2>&1; then
    patch --batch -p1 < "$KSU_PATCH"
else
    printf 'Error: KernelSU SUSFS patch cannot be applied cleanly.\n' >&2
    exit 1
fi

# Apply kernel SUSFS patch
printf '\n[5/5] Applying kernel SUSFS patch...\n'

cd "$KERNEL_ROOT"

KERNEL_PATCH="$PATCH_DIR/50_add_susfs_in_kernel-4.19.patch"

if patch --dry-run -p1 < "$KERNEL_PATCH" >/dev/null 2>&1; then
    patch --batch -p1 < "$KERNEL_PATCH"
else
    printf 'Error: Kernel SUSFS kernel patch cannot be applied cleanly.\n' >&2
    exit 1
fi

# Enable required configuration options in defconfig
DEFCONFIG="${KERNEL_DEFCONFIG:-}"

if [[ -z "$DEFCONFIG" ]]; then
    printf 'Error: Set KERNEL_DEFCONFIG before running this script.\n' >&2
    exit 1
fi

if [[ ! -f "$DEFCONFIG" ]]; then
    printf 'Error: Defconfig not found: %s\n' "$DEFCONFIG" >&2
    exit 1
fi

for option in \
    CONFIG_KSU \
    CONFIG_KSU_SUSFS \
    CONFIG_KSU_SUSFS_HAS_MAGIC_MOUNT; do

    sed -i "/^${option}=/d; /^# ${option} is not set$/d" "$DEFCONFIG"
    echo "${option}=y" >> "$DEFCONFIG"
done

printf '\n========================================\n'
printf ' KernelSU + SUSFS setup completed\n'
printf '========================================\n'
