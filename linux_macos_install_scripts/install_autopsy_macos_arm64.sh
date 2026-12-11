#!/bin/bash
# install_autopsy_macos_arm64.sh
#
# Full one-shot setup for Autopsy 4.23.1 on macOS Apple Silicon (arm64/aarch64).
# Run from the autopsy-4.23.1 directory:
#
#   chmod u+x linux_macos_install_scripts/install_autopsy_macos_arm64.sh
#   linux_macos_install_scripts/install_autopsy_macos_arm64.sh
#
# You will be prompted for your sudo password once (to install TSK into /usr/local).

set -e

SCRIPT_DIR="$( cd -- "$(dirname "$0")" >/dev/null 2>&1; pwd -P )"
AUTOPSY_DIR="$(dirname "$SCRIPT_DIR")"
TSK_SRC=~/src/sleuthkit
TSK_BRANCH=sleuthkit-4.15.0

echo "======================================================"
echo " Autopsy 4.23.1 — macOS arm64 Setup"
echo "======================================================"
echo ""

# ── 1. Check Homebrew ────────────────────────────────────
if ! command -v brew &>/dev/null; then
    echo "ERROR: Homebrew is required. Install from https://brew.sh then re-run."
    exit 1
fi

# ── 2. Install brew prerequisites ────────────────────────
echo "[1/6] Installing Homebrew prerequisites..."
brew install openjdk@17 ant automake libtool afflib libewf postgresql@15 testdisk libheif gstreamer

# Symlink so /usr/libexec/java_home -v 17 finds it
sudo ln -sfn "$(brew --prefix openjdk@17)/libexec/openjdk.jdk" \
    /Library/Java/JavaVirtualMachines/openjdk-17.jdk 2>/dev/null || true

export JAVA_HOME=$(/usr/libexec/java_home -v 17)
echo "   JAVA_HOME=$JAVA_HOME"

# ── 3. Build The Sleuth Kit from source ──────────────────
echo ""
echo "[2/6] Building The Sleuth Kit $TSK_BRANCH from source..."
mkdir -p "$(dirname "$TSK_SRC")"
chmod u+x "$SCRIPT_DIR/install_tsk_from_src.sh"

# Run without sudo (script ends with sudo make install which fails non-interactively)
set +e
"$SCRIPT_DIR/install_tsk_from_src.sh" -p "$TSK_SRC" -b "$TSK_BRANCH" 2>&1 | \
    grep -v "^sudo:"
set -e

# Install via DESTDIR workaround
echo ""
echo "[3/6] Installing TSK into /usr/local (needs sudo)..."
make -C "$TSK_SRC" install DESTDIR=/tmp/tsk_install
sudo cp -r /tmp/tsk_install/usr/local/. /usr/local/ 2>&1 | \
    grep -v "extended attributes" || true
rm -rf /tmp/tsk_install

# Verify
if [[ ! -f /usr/local/share/java/sleuthkit-4.15.0.jar ]]; then
    echo "ERROR: TSK install failed — sleuthkit-4.15.0.jar not found in /usr/local/share/java/"
    exit 1
fi
echo "   TSK installed OK."

# ── 4. Patch the TSK jar for arm64 ───────────────────────
echo ""
echo "[4/6] Patching sleuthkit-4.15.0.jar with arm64 native library..."
# The released jar only contains x86_64 libs. LibraryUtils looks for:
#   /NATIVELIBS/<os.arch><platform>/libtsk_jni.jnilib
# On Apple Silicon: os.arch=aarch64, platform=mac  →  NATIVELIBS/aarch64mac/

PATCH_DIR=/tmp/tsk_jar_patch_$$
mkdir -p "$PATCH_DIR/NATIVELIBS/aarch64mac"
cp "$AUTOPSY_DIR/autopsy/modules/ext/sleuthkit-4.15.0.jar" "$PATCH_DIR/"
cp /usr/local/lib/libtsk_jni.dylib "$PATCH_DIR/NATIVELIBS/aarch64mac/libtsk_jni.jnilib"
cp /usr/local/lib/libtsk_jni.dylib "$PATCH_DIR/NATIVELIBS/aarch64mac/libtsk_jni.dylib"

(cd "$PATCH_DIR" && jar uf sleuthkit-4.15.0.jar \
    NATIVELIBS/aarch64mac/libtsk_jni.jnilib \
    NATIVELIBS/aarch64mac/libtsk_jni.dylib)

cp "$PATCH_DIR/sleuthkit-4.15.0.jar" \
    "$AUTOPSY_DIR/autopsy/modules/ext/sleuthkit-4.15.0.jar"
sudo cp "$PATCH_DIR/sleuthkit-4.15.0.jar" \
    /usr/local/share/java/sleuthkit-4.15.0.jar 2>/dev/null || true
rm -rf "$PATCH_DIR"
echo "   Jar patched OK."

# ── 5. Run unix_setup.sh ─────────────────────────────────
echo ""
echo "[5/6] Running unix_setup.sh..."
cd "$AUTOPSY_DIR"
chmod u+x unix_setup.sh
./unix_setup.sh -j "$JAVA_HOME"

# ── 6. Configure macOS JNA / GStreamer paths ─────────────
echo ""
echo "[6/6] Configuring macOS JNA and GStreamer paths..."
chmod u+x "$SCRIPT_DIR/add_macos_jna.sh"
"$SCRIPT_DIR/add_macos_jna.sh" -i "$AUTOPSY_DIR"

# Extend JNA library path to cover Homebrew opt dirs
CONF="$AUTOPSY_DIR/etc/autopsy.conf"
# Remove any previous jna/java.library.path -J flags we added
sed -i '' \
    's| -J-Djna\.library\.path=[^ "]*||g;s| -J-Djava\.library\.path=[^ "]*||g' \
    "$CONF"
# Append them cleanly
sed -i '' \
    "s|-J--add-exports=javafx\.base/com\.sun\.javafx\.event=ALL-UNNAMED\"|-J--add-exports=javafx.base/com.sun.javafx.event=ALL-UNNAMED -J-Djna.library.path=/usr/local/lib:/opt/homebrew/opt/afflib/lib:/opt/homebrew/opt/libewf/lib:/opt/homebrew/lib -J-Djava.library.path=/usr/local/lib:/opt/homebrew/opt/afflib/lib:/opt/homebrew/opt/libewf/lib:/opt/homebrew/lib\"|" \
    "$CONF"

# ── Done ─────────────────────────────────────────────────
echo ""
echo "======================================================"
echo " Setup complete!"
echo ""
echo " To launch Autopsy:"
echo "   export JAVA_HOME=\$(/usr/libexec/java_home -v 17)"
echo "   $AUTOPSY_DIR/bin/autopsy --nosplash"
echo ""
echo " See .kiro/steering/autopsy-macos-setup.md for a full"
echo " explanation of every step and known macOS limitations."
echo "======================================================"
