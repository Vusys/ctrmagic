#!/bin/bash
#
# install.sh - Install Cut the Rope: Magic iOS 6 compatibility kit
#
# Run this ON the jailbroken iOS 6 device via SSH.
# Prerequisites: MobileSubstrate, ldid
# Optional: clang (org.coolstar.llvm-clang) for compiling from source
#
# Usage: Copy the stubs/ directory to /tmp on the device, then run:
#   cd /tmp && bash install.sh
#

set -e

STUBS_DIR="$(cd "$(dirname "$0")" && pwd)"
MS_DIR="/Library/MobileSubstrate/DynamicLibraries"
DYLIB_NAME="iOS7Stubs.dylib"
PLIST_NAME="iOS7Stubs.plist"
SOURCE_NAME="iOS7Stubs.m"
PATCHER_NAME="patch_binary"
PATCHER_SRC="patch_binary.c"
APP_BINARY_NAME="ctrm.premium"
BUNDLE_ID="com.zeptolab.ctrm"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

info()  { echo -e "${GREEN}[+]${NC} $1"; }
warn()  { echo -e "${YELLOW}[!]${NC} $1"; }
error() { echo -e "${RED}[-]${NC} $1"; exit 1; }

# --- Prerequisite checks ---

info "Checking prerequisites..."

# MobileSubstrate
if [ ! -d "$MS_DIR" ]; then
    error "MobileSubstrate not installed ($MS_DIR not found)"
fi

# ldid
if ! command -v ldid &>/dev/null; then
    error "ldid not found. Install it via Cydia."
fi

# Check for source files
if [ ! -f "$STUBS_DIR/$SOURCE_NAME" ]; then
    error "Source file not found: $STUBS_DIR/$SOURCE_NAME"
fi
if [ ! -f "$STUBS_DIR/$PLIST_NAME" ]; then
    error "Plist file not found: $STUBS_DIR/$PLIST_NAME"
fi
if [ ! -f "$STUBS_DIR/$PATCHER_SRC" ]; then
    error "Patcher source not found: $STUBS_DIR/$PATCHER_SRC"
fi

# --- Find the app ---

info "Locating $APP_BINARY_NAME app..."

APP_DIR=""
for d in /var/mobile/Applications/*/"$APP_BINARY_NAME.app"; do
    if [ -d "$d" ]; then
        APP_DIR="$d"
        break
    fi
done

if [ -z "$APP_DIR" ]; then
    error "App not found. Is Cut the Rope: Magic installed?"
fi

APP_BINARY="$APP_DIR/$APP_BINARY_NAME"
if [ ! -f "$APP_BINARY" ]; then
    error "Binary not found: $APP_BINARY"
fi

info "Found app: $APP_DIR"

# --- Backup the binary ---

BACKUP="$APP_BINARY.bak"
if [ ! -f "$BACKUP" ]; then
    info "Backing up binary to $BACKUP"
    cp "$APP_BINARY" "$BACKUP"
else
    info "Backup already exists: $BACKUP"
fi

# --- Compile or use pre-compiled dylib ---

DYLIB_PATH="$STUBS_DIR/$DYLIB_NAME"

if command -v clang &>/dev/null; then
    info "Compiling $DYLIB_NAME from source..."
    cd /tmp
    clang -arch armv7 -dynamiclib -fno-objc-arc -lobjc \
        -o "$DYLIB_NAME" "$STUBS_DIR/$SOURCE_NAME" \
        -Wl,-install_name,"$MS_DIR/$DYLIB_NAME"
    ldid -S "$DYLIB_NAME"
    DYLIB_PATH="/tmp/$DYLIB_NAME"
    info "Compiled and signed $DYLIB_NAME"
elif [ -f "$STUBS_DIR/$DYLIB_NAME" ]; then
    warn "clang not found, using pre-compiled $DYLIB_NAME"
    DYLIB_PATH="$STUBS_DIR/$DYLIB_NAME"
else
    error "clang not found and no pre-compiled $DYLIB_NAME available.
Install clang: apt-get install org.coolstar.llvm-clang"
fi

# --- Compile the binary patcher ---

PATCHER_PATH="/tmp/$PATCHER_NAME"

if command -v clang &>/dev/null; then
    info "Compiling binary patcher..."
    clang -arch armv7 -o "$PATCHER_PATH" "$STUBS_DIR/$PATCHER_SRC"
    info "Compiled $PATCHER_NAME"
elif [ -f "$STUBS_DIR/$PATCHER_NAME" ]; then
    warn "clang not found, using pre-compiled $PATCHER_NAME"
    PATCHER_PATH="$STUBS_DIR/$PATCHER_NAME"
else
    error "clang not found and no pre-compiled $PATCHER_NAME available."
fi

# --- Install the tweak ---

info "Installing MobileSubstrate tweak..."
cp "$DYLIB_PATH" "$MS_DIR/$DYLIB_NAME"
cp "$STUBS_DIR/$PLIST_NAME" "$MS_DIR/$PLIST_NAME"
info "Installed $DYLIB_NAME and $PLIST_NAME to $MS_DIR/"

# --- Install the StoreKit replacement dylib ---

info "Installing StoreKit replacement at /tmp/s.dylib..."
cp "$DYLIB_PATH" /tmp/s.dylib
info "Installed /tmp/s.dylib"

# --- Patch the binary ---

info "Restoring binary from backup (clean slate)..."
cp "$BACKUP" "$APP_BINARY"

info "Patching binary to load /tmp/s.dylib instead of StoreKit..."
"$PATCHER_PATH" "$APP_BINARY"

info "Re-signing binary..."
ldid -S "$APP_BINARY"

info "Binary patched and signed."

# --- Respring ---

info "Installation complete! Respringing..."
killall -9 SpringBoard 2>/dev/null || true

echo ""
info "Done. Launch Cut the Rope: Magic after SpringBoard restarts."
info "Debug log: /tmp/ios7stubs_debug.log"
