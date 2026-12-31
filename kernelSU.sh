
#!/usr/bin/env bash
set -Eeuo pipefail

readonly KSU_SETUP_URL="https://raw.githubusercontent.com/KernelSU-Next/KernelSU-Next/next/kernel/setup.sh"
readonly SUSFS_REPO="https://gitlab.com/simonpunk/susfs4ksu.git"
readonly SUSFS_BRANCH="kernel-4.19"

KERNEL_ROOT="$(pwd)"
KSU_DIR="$KERNEL_ROOT/KernelSU-Next/kernel"
SUSFS_DIR="$KERNEL_ROOT/susfs4ksu"

printf '========================================\n'
printf ' KernelSU-Next + SUSFS Setup\n'
printf '========================================\n'

# Check dependencies
for tool in curl git patch; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "ERROR: $tool is required."
        exit 1
    }
done

# 1. Install KernelSU-Next using original method
echo
echo "[1/5] Installing KernelSU-Next Legacy..."

curl -LSs "$KSU_SETUP_URL" | bash -s legacy

# 2. Verify actual KernelSU directory
echo
echo "[2/5] Checking KernelSU-Next directory..."

if [[ ! -d "$KSU_DIR" ]]; then
    echo "ERROR: KernelSU-Next directory not found: $KSU_DIR"
    echo "Directories in kernel root:"
    ls -la
    exit 1
fi

echo "KernelSU directory: $KSU_DIR"

# 3. Clone SUSFS
echo
echo "[3/5] Cloning SUSFS..."

if [[ ! -d "$SUSFS_DIR/.git" ]]; then
    if [[ -e "$SUSFS_DIR" ]]; then
        echo "ERROR: $SUSFS_DIR exists but is not a Git repository."
        exit 1
    fi

    git clone --depth=1 --branch "$SUSFS_BRANCH" \
        "$SUSFS_REPO" "$SUSFS_DIR"
else
    echo "SUSFS repository already exists. Updating..."
    git -C "$SUSFS_DIR" fetch --depth=1 origin "$SUSFS_BRANCH"
    git -C "$SUSFS_DIR" checkout -B "$SUSFS_BRANCH" FETCH_HEAD
fi

PATCH_DIR="$SUSFS_DIR/kernel_patches"

KERNEL_PATCH="$PATCH_DIR/50_add_susfs_in_kernel-4.19.patch"
KSU_PATCH="$PATCH_DIR/KernelSU/10_enable_susfs_for_ksu.patch"

# Check required files
for file in \
    "$KERNEL_PATCH" \
    "$KSU_PATCH" \
    "$PATCH_DIR/fs/susfs.c" \
    "$PATCH_DIR/include/linux/susfs.h"; do

    if [[ ! -f "$file" ]]; then
        echo "ERROR: Missing SUSFS file: $file"
        exit 1
    fi
done

# 4. Copy SUSFS source files
echo
echo "[4/5] Copying SUSFS source files..."

for file in fs/susfs.c include/linux/susfs.h; do
    source="$PATCH_DIR/$file"
    destination="$KERNEL_ROOT/$file"

    mkdir -p "$(dirname "$destination")"

    if [[ -f "$destination" ]]; then
        if cmp -s "$source" "$destination"; then
            echo "Already present: $file"
        else
            echo "ERROR: Existing $file differs from SUSFS source."
            echo "Not overwriting existing kernel file."
            exit 1
        fi
    else
        cp "$source" "$destination"
        echo "Copied: $file"
    fi
done

# Apply patch helper
apply_patch() {
    local directory="$1"
    local patch_file="$2"
    local description="$3"

    echo
    echo "$description"

    if patch --batch --forward --dry-run -p1 \
        -d "$directory" < "$patch_file" >/dev/null 2>&1; then

        patch --batch --forward -p1 \
            -d "$directory" < "$patch_file"

    elif patch --batch --reverse --dry-run -p1 \
        -d "$directory" < "$patch_file" >/dev/null 2>&1; then

        echo "Patch already applied. Skipping."

    else
        echo "ERROR: Patch cannot be applied cleanly: $patch_file"
        exit 1
    fi
}

# Apply KernelSU patch first
apply_patch \
    "$KSU_DIR" \
    "$KSU_PATCH" \
    "[5/5] Applying SUSFS KernelSU patch..."

# Apply kernel patch
apply_patch \
    "$KERNEL_ROOT" \
    "$KERNEL_PATCH" \
    "Applying SUSFS Linux 4.19 kernel patch..."

# 5. Enable required defconfig options
echo
echo "Enabling SUSFS configuration..."

DEFCONFIG="${KERNEL_DEFCONFIG:-}"

if [[ -z "$DEFCONFIG" ]]; then
    echo "ERROR: KERNEL_DEFCONFIG is not set."
    exit 1
fi

if [[ ! -f "$DEFCONFIG" ]]; then
    echo "ERROR: Defconfig not found: $DEFCONFIG"
    exit 1
fi

for option in \
    CONFIG_KSU \
    CONFIG_KSU_SUSFS \
    CONFIG_KSU_SUSFS_HAS_MAGIC_MOUNT; do

    sed -i \
        -e "/^${option}=/d" \
        -e "/^# ${option} is not set$/d" \
        "$DEFCONFIG"

    echo "${option}=y" >> "$DEFCONFIG"
done

echo
echo "========================================"
echo " KernelSU + SUSFS setup completed!"
echo "========================================"
echo "KernelSU: $KSU_DIR"
echo "SUSFS:    $SUSFS_DIR"
echo "Defconfig: $DEFCONFIG"
