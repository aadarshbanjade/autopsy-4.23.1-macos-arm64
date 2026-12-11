# Autopsy 4.23.1 — macOS (Apple Silicon) Setup Guide

This document records every non-obvious step required to get Autopsy 4.23.1 running
on macOS with Apple Silicon (arm64/aarch64). Follow this before investigating any
install issue — all major crashes were already diagnosed and solved here.

---

## Prerequisites (Homebrew)

All of the following must be installed. Most are already present on a dev Mac.

```zsh
brew install openjdk@17 ant automake libtool afflib libewf postgresql@15 testdisk libheif gstreamer
```

Symlink Java 17 so the system JVM picker finds it:

```zsh
sudo ln -sfn $(brew --prefix openjdk@17)/libexec/openjdk.jdk /Library/Java/JavaVirtualMachines/openjdk-17.jdk
```

---

## Step 1 — Build The Sleuth Kit 4.15.0 from source

Autopsy 4.23.1 requires **sleuthkit-4.15.0.jar** exactly (see `unix_setup.sh` line `TSK_VERSION=4.15.0`).
No pre-built arm64 binary exists; it must be compiled.

```zsh
export JAVA_HOME=$(/usr/libexec/java_home -v 17)
mkdir -p ~/src
chmod u+x linux_macos_install_scripts/install_tsk_from_src.sh
linux_macos_install_scripts/install_tsk_from_src.sh -p ~/src/sleuthkit -b sleuthkit-4.15.0
```

The script ends with `sudo make install` which will fail non-interactively. Work around it:

```zsh
cd ~/src/sleuthkit
make install DESTDIR=/tmp/tsk_install       # no sudo needed
sudo cp -r /tmp/tsk_install/usr/local/. /usr/local/
# "unable to copy extended attributes" on /usr/local/. is harmless — files are copied fine
```

---

## Step 2 — Patch the TSK jar for arm64

**This is the critical non-obvious fix.**

The released `sleuthkit-4.15.0.jar` only bundles Intel (x86_64) native libraries inside
`NATIVELIBS/amd64/mac/` and `NATIVELIBS/x86_64/mac/`. On Apple Silicon, Java reports
`os.arch=aarch64`, and `LibraryUtils` constructs the lookup path as:

```
/NATIVELIBS/aarch64mac/libtsk_jni.jnilib
```

That path does not exist in the released jar, causing the error:

> Problem with Sleuth Kit JNI. Test call failed!
> java.lang.UnsatisfiedLinkError: 'java.lang.String org.sleuthkit.datamodel.SleuthkitJNI.getVersionNat()'

Fix: inject the freshly compiled arm64 dylib into the jar under the correct path.

```zsh
cd /tmp && mkdir tsk_patch && cd tsk_patch
cp /Users/aadarsh/college/cybersec_cse/week_7/autopsy-4.23.1/autopsy/modules/ext/sleuthkit-4.15.0.jar .

mkdir -p NATIVELIBS/aarch64mac
cp /usr/local/lib/libtsk_jni.dylib NATIVELIBS/aarch64mac/libtsk_jni.jnilib
cp /usr/local/lib/libtsk_jni.dylib NATIVELIBS/aarch64mac/libtsk_jni.dylib

jar uf sleuthkit-4.15.0.jar NATIVELIBS/aarch64mac/libtsk_jni.jnilib NATIVELIBS/aarch64mac/libtsk_jni.dylib

cp sleuthkit-4.15.0.jar \
  /Users/aadarsh/college/cybersec_cse/week_7/autopsy-4.23.1/autopsy/modules/ext/sleuthkit-4.15.0.jar
```

---

## Step 3 — Run unix_setup.sh

```zsh
export JAVA_HOME=$(/usr/libexec/java_home -v 17)
cd /Users/aadarsh/college/cybersec_cse/week_7/autopsy-4.23.1
chmod u+x unix_setup.sh
./unix_setup.sh -j "$JAVA_HOME"
```

Expected output ends with:
> Application is now configured. You can execute bin/autopsy to start it

The two `chmod` warnings about `autopsy/markmckinnon/export*` are harmless (Windows-only tools).

---

## Step 4 — Configure macOS JNA paths

```zsh
chmod u+x linux_macos_install_scripts/add_macos_jna.sh
linux_macos_install_scripts/add_macos_jna.sh \
  -i /Users/aadarsh/college/cybersec_cse/week_7/autopsy-4.23.1
```

This writes GStreamer paths into `etc/autopsy.conf`.

---

## Step 5 — Extend JNA library path in autopsy.conf

`add_macos_jna.sh` only adds `/usr/local/lib`. The dylib dependencies also live in
Homebrew opt dirs. In `etc/autopsy.conf`, find the `default_options` line and append:

```
-J-Djna.library.path=/usr/local/lib:/opt/homebrew/opt/afflib/lib:/opt/homebrew/opt/libewf/lib:/opt/homebrew/lib
-J-Djava.library.path=/usr/local/lib:/opt/homebrew/opt/afflib/lib:/opt/homebrew/opt/libewf/lib:/opt/homebrew/lib
```

This is already done in the current `etc/autopsy.conf` in this repo.

---

## Launching Autopsy

```zsh
export JAVA_HOME=$(/usr/libexec/java_home -v 17)
/Users/aadarsh/college/cybersec_cse/week_7/autopsy-4.23.1/bin/autopsy --nosplash
```

Use `--nosplash` on first launch — the splash screen can hide a dialog that makes it
look like Autopsy has stalled.

---

## Known macOS Limitations (not bugs, by design)

Per the official Autopsy docs (`Running_Linux_OSX.md`):

- Video thumbnails — not supported (no OpenCV for arm64)
- Recent Activity module — not functional
- LEAPP processors — not functional  
- HEIF processing — not functional
- VHD / VMDK disk images — not supported on macOS

---

## Expected Warnings (safe to ignore)

| Warning | Reason |
|---|---|
| `Log4j API could not find a logging provider` | Autopsy uses an older log4j; non-fatal |
| `Failed to load core OpenCV library` | OpenCV not available on macOS arm64; affects only video thumbnails |
| `chmod: autopsy/markmckinnon/export*: No such file or directory` | Windows-only scripts, absent on macOS |
| `unable to copy extended attributes to /usr/local/.` | macOS SIP restriction on dir xattrs; files copy fine |

---

## One-shot install script

`linux_macos_install_scripts/install_autopsy_macos_arm64.sh` (see that file) wraps
all steps above into a single command.
