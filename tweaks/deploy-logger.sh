#!/bin/bash
# Deploy CTRMLogger to an iOS 8.4.1 device
# Usage: ./deploy-logger.sh <device-ip> [password]

set -e

DEVICE_IP="${1:?Usage: $0 <device-ip> [password]}"
DEVICE_PASS="${2:-alpine}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

echo "==> Copying source to device..."
sshpass -p "$DEVICE_PASS" scp -o StrictHostKeyChecking=no \
    "$SCRIPT_DIR/CTRMLogger.m" \
    "$SCRIPT_DIR/CTRMLogger.plist" \
    "mobile@${DEVICE_IP}:/tmp/"

echo "==> Compiling on device..."
sshpass -p "$DEVICE_PASS" ssh -o StrictHostKeyChecking=no "mobile@${DEVICE_IP}" \
    "cd /tmp && clang -arch armv7 -dynamiclib -fno-objc-arc -lobjc \
    -o CTRMLogger.dylib CTRMLogger.m \
    -Wl,-install_name,/Library/MobileSubstrate/DynamicLibraries/CTRMLogger.dylib"

echo "==> Signing..."
sshpass -p "$DEVICE_PASS" ssh -o StrictHostKeyChecking=no "mobile@${DEVICE_IP}" \
    "ldid -S /tmp/CTRMLogger.dylib"

echo "==> Installing (needs root)..."
sshpass -p "$DEVICE_PASS" ssh -o StrictHostKeyChecking=no "root@${DEVICE_IP}" \
    "cp /tmp/CTRMLogger.dylib /Library/MobileSubstrate/DynamicLibraries/ && \
     cp /tmp/CTRMLogger.plist /Library/MobileSubstrate/DynamicLibraries/ && \
     chmod 755 /Library/MobileSubstrate/DynamicLibraries/CTRMLogger.dylib"

echo "==> Installed. Launch the app, then pull the log:"
echo "    sshpass -p '$DEVICE_PASS' scp mobile@${DEVICE_IP}:/var/mobile/Documents/ctrm_api_trace.log ."
echo ""
echo "==> To uninstall:"
echo "    ssh root@${DEVICE_IP} 'rm /Library/MobileSubstrate/DynamicLibraries/CTRMLogger.*'"
