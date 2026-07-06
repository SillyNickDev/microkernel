#!/bin/bash
# ==============================================================================
# MicroKernel Build Script
# scripts/build.sh
# ==============================================================================

set -euo pipefail

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Script directory
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"

cd "$ROOT_DIR"

# Add commonly installed local toolchains to PATH for Windows/MSYS environments
LOCAL_BIN="/c/Users/NickDoberman/AppData/Local/bin/NASM"
if [[ -d "$LOCAL_BIN" ]]; then
    export PATH="$LOCAL_BIN:$PATH"
fi

mkdir -p build

echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}MicroKernel Build Script${NC}"
echo -e "${GREEN}========================================${NC}"

resolve_tool() {
    local candidate
    for candidate in "$@"; do
        if command -v "$candidate" >/dev/null 2>&1; then
            command -v "$candidate"
            return 0
        fi
        if [[ "$OSTYPE" == msys* || "$OSTYPE" == cygwin* ]]; then
            if command -v where.exe >/dev/null 2>&1; then
                local found
                found="$(where.exe "$candidate" 2>/dev/null | head -n 1 || true)"
                if [[ -n "$found" ]]; then
                    echo "$found"
                    return 0
                fi
            fi
        fi
    done
    return 1
}

# Check for required tools
echo -e "${YELLOW}Checking required tools...${NC}"

check_tool() {
    local label="$1"
    shift
    local resolved
    if resolved="$(resolve_tool "$@")"; then
        echo "  ✓ $resolved"
        return 0
    fi
    echo -e "${RED}Error: $label is not installed${NC}"
    echo "Please install $label and try again"
    exit 1
}

check_tool nasm nasm nasm.exe
check_tool ld ld ld.exe x86_64-elf-ld
check_tool objcopy objcopy objcopy.exe llvm-objcopy llvm-objcopy.exe
check_tool dd dd dd.exe

MAKE_CMD="$(resolve_tool make gmake mingw32-make make.exe gmake.exe mingw32-make.exe || true)"
if [[ -z "$MAKE_CMD" ]]; then
    echo -e "${RED}Error: make is not installed${NC}"
    echo "Please install GNU make or mingw32-make and try again"
    exit 1
fi

echo "  ✓ $MAKE_CMD (build tool)"

# Optional tools
echo -e "${YELLOW}Checking optional tools...${NC}"
if command -v qemu-system-x86_64 &> /dev/null; then
    echo "  ✓ qemu-system-x86_64 (for testing)"
else
    echo "  ○ qemu-system-x86_64 (not found - won't be able to test)"
fi

if command -v grub-mkrescue &> /dev/null; then
    echo "  ✓ grub-mkrescue (for ISO creation)"
else
    echo "  ○ grub-mkrescue (not found - won't be able to create ISO)"
fi

# Parse arguments
TARGET="${1:-all}"

echo ""
echo -e "${YELLOW}Building target: ${TARGET}${NC}"
echo ""

case "$TARGET" in
    all)
        "$MAKE_CMD" all
        ;;
    bios)
        "$MAKE_CMD" "$PWD/build/microkernel-bios.img"
        ;;
    uefi)
        "$MAKE_CMD" uefi
        ;;
    iso)
        "$MAKE_CMD" iso
        ;;
    clean)
        "$MAKE_CMD" clean
esac

echo ""
echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}Build complete!${NC}"
echo -e "${GREEN}========================================${NC}"

if [ -f "build/microkernel-bios.img" ]; then
    echo "  BIOS image:     build/microkernel-bios.img"
    echo "    Run with:     make run-bios"
fi

if [ -f "build/microkernel-mb2.elf" ]; then
    echo "  Multiboot2 ELF: build/microkernel-mb2.elf"
fi

if [ -f "build/microkernel.iso" ]; then
    echo "  Bootable ISO:   build/microkernel.iso"
    echo "    Run with:     make run-iso"
fi

if [ -f "build/microkernel-uefi.img" ]; then
    echo "  UEFI image:     build/microkernel-uefi.img"
    echo "    Run with:     make run-uefi"
fi
