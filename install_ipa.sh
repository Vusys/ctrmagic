#!/bin/bash

# Install IPA to jailbroken iPad
# Device: mobile@192.168.1.130 (password: alpine)

IPA_FILE="Cut_the_Rope__Magic_1.0.0_ios_7.0.ipa"
DEVICE_USER="mobile"
DEVICE_HOST="192.168.1.147"
DEVICE_PASS="alpine"

# Check if sshpass is installed
if ! command -v sshpass &> /dev/null; then
    echo "sshpass is required. Install with: sudo pacman -S sshpass"
    exit 1
fi

echo "=== Kingdom Rush Origins HD IPA Installer ==="
echo ""

# Check if IPA exists
if [ ! -f "$IPA_FILE" ]; then
    echo "Error: IPA file not found: $IPA_FILE"
    exit 1
fi

echo "[1/3] Copying IPA to iPad..."
sshpass -p "$DEVICE_PASS" scp -o StrictHostKeyChecking=no "$IPA_FILE" "${DEVICE_USER}@${DEVICE_HOST}:/var/mobile/magic.ipa"

if [ $? -ne 0 ]; then
    echo "Error: Failed to copy IPA to device"
    exit 1
fi

echo "[2/3] Installing IPA on device..."
# Try different installation methods available on jailbroken devices
sshpass -p "$DEVICE_PASS" ssh -o StrictHostKeyChecking=no "${DEVICE_USER}@${DEVICE_HOST}" << 'EOF'
ipainstaller -i /var/mobile/magic.ipa
EOF

if [ $? -ne 0 ]; then
    echo "Warning: Installation may have failed. Check the device."
fi

echo "[3/3] Refreshing SpringBoard..."
sshpass -p "$DEVICE_PASS" ssh -o StrictHostKeyChecking=no "${DEVICE_USER}@${DEVICE_HOST}" "uicache 2>/dev/null || killall SpringBoard 2>/dev/null || true"

echo ""
echo "=== Installation complete ==="
echo "Check your iPad for the Origins HD app."
