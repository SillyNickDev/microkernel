#!/bin/bash
# ==============================================================================
# MicroKernel Secure Boot Key Generation Script
# scripts/generate_keys.sh
# ==============================================================================

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KEYS_DIR="$SCRIPT_DIR/../keys"

echo "=========================================="
echo "Secure Boot Key Generation"
echo "=========================================="

# Create keys directory
mkdir -p "$KEYS_DIR"
cd "$KEYS_DIR"

# Check for OpenSSL
if ! command -v openssl &> /dev/null; then
    echo "Error: OpenSSL is required"
    exit 1
fi

echo ""
echo "Generating Machine Owner Key (MOK)..."
echo ""

# Generate private key
openssl req -new -x509 \
    -newkey rsa:2048 \
    -keyout MOK.key \
    -out MOK.crt \
    -days 3650 \
    -nodes \
    -subj "/CN=MicroKernel Secure Boot Key/O=MicroKernel/"

# Convert to DER format (needed for enrollment)
openssl x509 -in MOK.crt -out MOK.der -outform DER

# Create GUID for the key
GUID=$(uuidgen 2>/dev/null || cat /proc/sys/kernel/random/uuid)
echo "$GUID" > MOK.guid

echo ""
echo "=========================================="
echo "Keys generated successfully!"
echo "=========================================="
echo ""
echo "Files created in $KEYS_DIR:"
echo "  MOK.key  - Private key (KEEP SECRET!)"
echo "  MOK.crt  - Certificate (PEM format)"
echo "  MOK.der  - Certificate (DER format, for enrollment)"
echo "  MOK.guid - Key GUID"
echo ""
echo "To sign a UEFI binary:"
echo "  sbsign --key MOK.key --cert MOK.crt --output signed.efi unsigned.efi"
echo ""
echo "To enroll the key:"
echo "  1. Copy MOK.der to a USB drive"
echo "  2. Use mokutil: mokutil --import MOK.der"
echo "  3. Reboot and approve in MOK Manager"
echo ""
echo "Or enroll through UEFI firmware setup"
echo ""
