#!/usr/bin/env bash
set -euo pipefail

project=$1
cache_dir="$project/.theos-cache"
export THEOS="${THEOS:-$HOME/theos}"
mkdir -p "$HOME/.local/bin" "$HOME/.local/lib"

# In WSL2 NAT mode, inherited 127.0.0.1 / localhost proxy variables point to WSL itself rather than Windows
if grep -qiE "microsoft|wsl" /proc/sys/kernel/osrelease 2>/dev/null; then
  for pvar in http_proxy https_proxy all_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY; do
    pval="${!pvar:-}"
    if [[ "$pval" == *"127.0.0.1"* ]] || [[ "$pval" == *"localhost"* ]]; then
      unset "$pvar" || true
    fi
  done
fi

# Ubuntu 22.04 / 24.04 WSL2 compatibility shim: prebuilt libLLVM-10.so requires libtinfo.so.5 (NCURSES_TINFO_5.0.19991023)
if ! ldconfig -p 2>/dev/null | grep -q "libtinfo\.so\.5" && [ ! -s "$HOME/.local/lib/libtinfo.so.5" ]; then
  tinfo_tmp=$(mktemp -d)
  cat > "$tinfo_tmp/tinfo5.c" << 'CEOF'
int setupterm(const char *term, int filedes, int *errret) { (void)term; (void)filedes; if (errret) *errret = 1; return 0; }
int tigetnum(const char *capname) { (void)capname; return 8; }
void *set_curterm(void *nterm) { return nterm; }
int del_curterm(void *oterm) { (void)oterm; return 0; }
CEOF
  cat > "$tinfo_tmp/tinfo5.map" << 'MEOF'
NCURSES_TINFO_5.0.19991023 {
  global:
    setupterm;
    tigetnum;
    set_curterm;
    del_curterm;
  local:
    *;
};
MEOF
  sys_cc=""
  for cand in /usr/bin/gcc /usr/bin/cc /usr/bin/clang; do
    if [ -x "$cand" ]; then sys_cc="$cand"; break; fi
  done
  if [ -n "$sys_cc" ]; then
    PATH="/usr/bin:/bin" "$sys_cc" -B/usr/bin -shared -fPIC -O2 "$tinfo_tmp/tinfo5.c" \
      -Wl,--version-script="$tinfo_tmp/tinfo5.map" \
      -Wl,-soname,libtinfo.so.5 \
      -o "$HOME/.local/lib/libtinfo.so.5"
  fi
  rm -rf "$tinfo_tmp"
fi
export LD_LIBRARY_PATH="$HOME/.local/lib:${LD_LIBRARY_PATH:-}"
export PATH="$HOME/.local/bin:$THEOS/toolchain/linux/iphone/bin:$PATH"

extract_strip_top() {
  local archive=$1
  local dest=$2
  mkdir -p "$dest"
  tar -xzf "$archive" -C "$dest" --strip-components=1
}

# 1. Auto-bootstrap Theos core & vendor submodules from host cache if missing
if [ ! -f "$THEOS/makefiles/common.mk" ] || [ ! -d "$THEOS/vendor/include" ] || [ ! -d "$THEOS/vendor/lib" ]; then
  echo "[theos] Installing Theos into $THEOS..."
  mkdir -p "$THEOS"
  extract_strip_top "$cache_dir/theos-master.tar.gz" "$THEOS"
  extract_strip_top "$cache_dir/theos-headers.tar.gz" "$THEOS/vendor/include"
  extract_strip_top "$cache_dir/theos-lib.tar.gz" "$THEOS/vendor/lib"
  extract_strip_top "$cache_dir/theos-logos.tar.gz" "$THEOS/vendor/logos"
  extract_strip_top "$cache_dir/theos-nic.tar.gz" "$THEOS/vendor/nic"
  extract_strip_top "$cache_dir/theos-dm.pl.tar.gz" "$THEOS/vendor/dm.pl"
fi
mkdir -p "$THEOS/vendor/include/.git" "$THEOS/vendor/lib/.git"

# 2. Auto-bootstrap iPhoneOS11.4.sdk (clean arm64 device TBDs + supports deployment target iOS 7.0)
if [ ! -d "$THEOS/sdks/iPhoneOS11.4.sdk/System/Library/Frameworks/JavaScriptCore.framework" ]; then
  echo "[theos] Installing iPhoneOS11.4.sdk..."
  mkdir -p "$THEOS/sdks"
  tar -xJf "$cache_dir/iPhoneOS11.4.sdk.tar.xz" -C "$THEOS/sdks"
fi

# 3. Auto-bootstrap Linux iOS arm64 Clang/ld64 toolchain
if [ "$(uname -s)" = "Linux" ]; then
  if [ ! -x "$THEOS/toolchain/linux/iphone/bin/arm64-apple-darwin14-ld" ] && [ ! -x "$THEOS/toolchain/linux/iphone/bin/ld" ]; then
    echo "[theos] Installing Linux iOS arm64 Clang toolchain..."
    mkdir -p "$THEOS/toolchain"
    tar --lzma -xf "$cache_dir/linux-ios-arm64e-clang-toolchain.tar.lzma" -C "$THEOS/toolchain"
    if [ -d "$THEOS/toolchain/ios-arm64e-clang-toolchain" ] && [ ! -d "$THEOS/toolchain/linux/iphone" ]; then
      mkdir -p "$THEOS/toolchain/linux"
      mv "$THEOS/toolchain/ios-arm64e-clang-toolchain" "$THEOS/toolchain/linux/iphone"
    fi
  fi
fi

# 4. Auto-bootstrap ldid ad-hoc Mach-O code signer
if ! command -v ldid >/dev/null 2>&1; then
  arch=$(uname -m)
  ldid_src="$cache_dir/ldid_linux_x86_64"
  if [ "$arch" = "aarch64" ] || [ "$arch" = "arm64" ]; then
    ldid_src="$cache_dir/ldid_linux_aarch64"
  fi
  echo "[theos] Installing ldid into $HOME/.local/bin/ldid..."
  cp "$ldid_src" "$HOME/.local/bin/ldid"
  chmod 0755 "$HOME/.local/bin/ldid"
fi

if [ ! -d "$project/src/native" ]; then
  echo "Error: missing native source directory at $project/src/native" >&2
  exit 1
fi

if [ ! -f "$project/dist/bundle.js" ]; then
  echo "Error: missing $project/dist/bundle.js (run build.ts first)" >&2
  exit 1
fi

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

cp -R "$project/src/native/." "$work/"
cp -R "$project/Resources" "$work/Resources"
cd "$work"

# Strip any CRLF line endings from Windows git checkouts so GNU Make & plists never fail
find "$work" -type f \( -name "Makefile" -o -name "*.mk" -o -name "*.m" -o -name "*.h" -o -name "*.plist" -o -name "*.sh" \) -exec sed -i 's/\r$//' {} +

mkdir -p includes
ln -sfn "$THEOS/sdks/iPhoneOS11.4.sdk/System/Library/Frameworks/JavaScriptCore.framework/Headers" includes/JavaScriptCore

make FINALPACKAGE=1 all

app=".theos/obj/AirTransfer7.app"
if [ ! -f "$app/AirTransfer7" ]; then
  app=$(find .theos/obj -maxdepth 3 -type d -name "AirTransfer7.app" ! -path "*.dSYM*" | sort | sed -n '1p')
fi

daemon_bin=".theos/obj/airtransfer7d"
if [ ! -f "$daemon_bin" ]; then
  daemon_bin=$(find .theos/obj -maxdepth 3 -type f -name "airtransfer7d" ! -path "*.dSYM*" | sort | sed -n '1p')
fi

tweak_bin=".theos/obj/AirTransferTweak.dylib"
if [ ! -f "$tweak_bin" ]; then
  tweak_bin=$(find .theos/obj -maxdepth 3 -type f -name "AirTransferTweak.dylib" ! -path "*.dSYM*" | sort | sed -n '1p')
fi

photos_bin=".theos/obj/AirTransferPhotos.dylib"
if [ ! -f "$photos_bin" ]; then
  photos_bin=$(find .theos/obj -maxdepth 3 -type f -name "AirTransferPhotos.dylib" ! -path "*.dSYM*" | sort | sed -n '1p')
fi

if [ -z "$app" ] || [ ! -f "$app/AirTransfer7" ]; then
  echo "Error: compiled AirTransfer7.app/AirTransfer7 binary not found" >&2
  exit 1
fi

if [ -z "$daemon_bin" ] || [ ! -f "$daemon_bin" ]; then
  echo "Error: compiled airtransfer7d binary not found" >&2
  exit 1
fi

if [ -z "$tweak_bin" ] || [ ! -f "$tweak_bin" ]; then
  echo "Error: compiled AirTransferTweak.dylib binary not found" >&2
  exit 1
fi

if [ -z "$photos_bin" ] || [ ! -f "$photos_bin" ]; then
  echo "Error: compiled AirTransferPhotos.dylib binary not found" >&2
  exit 1
fi

# Stage daemon + tweak + assetsd photos helper + BulletinBoard plugin deployment bundle inside $work (never create subdirectories inside $project/dist!)
daemon_stage="$work/daemon-stage"
mkdir -p "$daemon_stage"

cp "$daemon_bin" "$daemon_stage/airtransfer7d"
chmod 0755 "$daemon_stage/airtransfer7d"
if [ -f "$work/daemon/entitlements.plist" ]; then
  ldid -S"$work/daemon/entitlements.plist" "$daemon_stage/airtransfer7d"
else
  ldid -S "$daemon_stage/airtransfer7d"
fi

cp "$tweak_bin" "$daemon_stage/AirTransferTweak.dylib"
chmod 0755 "$daemon_stage/AirTransferTweak.dylib"
ldid -S "$daemon_stage/AirTransferTweak.dylib"

cp "$work/tweak/AirTransferTweak.plist" "$daemon_stage/AirTransferTweak.plist"
chmod 0644 "$daemon_stage/AirTransferTweak.plist"

cp "$photos_bin" "$daemon_stage/AirTransferPhotos.dylib"
chmod 0755 "$daemon_stage/AirTransferPhotos.dylib"
ldid -S "$daemon_stage/AirTransferPhotos.dylib"

cp "$work/photos/AirTransferPhotos.plist" "$daemon_stage/AirTransferPhotos.plist"
chmod 0644 "$daemon_stage/AirTransferPhotos.plist"

stage_bulletin() {
  local name="$1" resources="$2" bundle target
  bundle=".theos/obj/$name.bundle"
  if [ ! -f "$bundle/$name" ]; then
    bundle=$(find .theos/obj -maxdepth 3 -type d -name "$name.bundle" ! -path "*.dSYM*" | sort | sed -n '1p')
  fi
  if [ -z "$bundle" ] || [ ! -f "$bundle/$name" ]; then
    echo "Error: missing compiled $name.bundle/$name" >&2
    exit 1
  fi
  target="$daemon_stage/$name.bundle"
  mkdir -p "$target"
  cp "$bundle/$name" "$target/$name"
  cp "$work/bulletin/$resources/Info.plist" "$target/Info.plist"
  chmod 0755 "$target" "$target/$name"
  chmod 0644 "$target/Info.plist"
  ldid -S "$target/$name"
}
stage_bulletin AirTransferBulletin Resources
stage_bulletin AirTransferVideosBulletin VideoResources

cp "$work/com.airtransfer7.daemon.plist" "$daemon_stage/com.airtransfer7.daemon.plist"
chmod 0644 "$daemon_stage/com.airtransfer7.daemon.plist"

cp "$project/dist/bundle.js" "$daemon_stage/bundle.js"
chmod 0644 "$daemon_stage/bundle.js"

cat > "$daemon_stage/install.sh" << 'EOF'
#!/bin/sh
set -eu

DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
APP_SRC="$DIR/../AirTransfer7.app"
if [ -d "$DIR/AirTransfer7.app" ]; then
  APP_SRC="$DIR/AirTransfer7.app"
elif [ -f "$DIR/../AirTransfer7" ]; then
  APP_SRC=$(CDPATH= cd -- "$DIR/.." && pwd)
fi

echo "[0/7] Cleaning up legacy jsc_daemon if present..."
launchctl unload /Library/LaunchDaemons/com.local.jscdaemon.plist 2>/dev/null || true
rm -f /Library/LaunchDaemons/com.local.jscdaemon.plist /usr/local/bin/jsc_daemon
killall -9 jsc_daemon 2>/dev/null || true

echo "[1/7] Installing /usr/local/bin/airtransfer7d..."
mkdir -p /usr/local/bin
cp "$DIR/airtransfer7d" /usr/local/bin/airtransfer7d
chown root:wheel /usr/local/bin/airtransfer7d 2>/dev/null || true
chmod 0755 /usr/local/bin/airtransfer7d

echo "[2/7] Installing /var/mobile/Library/AirTransfer7/bundle.js..."
mkdir -p /var/mobile/Library/AirTransfer7 /var/mobile/Library/AirTransfer7/inbox /var/mobile/Library/AirTransfer7/video_queue /var/mobile/Library/AirTransfer7/cache /var/mobile/Library/AirTransfer7/notify_queue /var/mobile/Media/PhotoData/AirTransfer7IPC
cp "$DIR/bundle.js" /var/mobile/Library/AirTransfer7/bundle.js
if [ ! -f /var/mobile/Library/AirTransfer7/.state ]; then
  printf "0" > /var/mobile/Library/AirTransfer7/.state
fi
chown -R mobile:mobile /var/mobile/Library/AirTransfer7 /var/mobile/Media/PhotoData/AirTransfer7IPC 2>/dev/null || true
chmod 0755 /var/mobile/Library/AirTransfer7 /var/mobile/Library/AirTransfer7/inbox /var/mobile/Library/AirTransfer7/video_queue /var/mobile/Library/AirTransfer7/cache /var/mobile/Library/AirTransfer7/notify_queue /var/mobile/Media/PhotoData/AirTransfer7IPC
chmod 0644 /var/mobile/Library/AirTransfer7/bundle.js /var/mobile/Library/AirTransfer7/.state
if command -v sqlite3 >/dev/null 2>&1 && [ -f /var/mobile/Library/TCC/TCC.db ]; then
  sqlite3 /var/mobile/Library/TCC/TCC.db \
    "INSERT OR REPLACE INTO access (service, client, client_type, allowed, prompt_count) VALUES ('kTCCServicePhotos', 'com.airtransfer7.daemon', 0, 1, 1);" \
    2>/dev/null || true
fi

if [ -d "$APP_SRC" ] && [ "$APP_SRC" != "/Applications/AirTransfer7.app" ]; then
  echo "[3/7] Installing /Applications/AirTransfer7.app..."
  rm -rf /Applications/AirTransfer7.app
  cp -R "$APP_SRC" /Applications/AirTransfer7.app
  chown -R root:wheel /Applications/AirTransfer7.app 2>/dev/null || true
  chmod 0755 /Applications/AirTransfer7.app /Applications/AirTransfer7.app/AirTransfer7
fi

echo "[4/7] Installing SpringBoard & assetsd tweaks into /Library/MobileSubstrate/DynamicLibraries..."
mkdir -p /Library/MobileSubstrate/DynamicLibraries
cp "$DIR/AirTransferTweak.dylib" /Library/MobileSubstrate/DynamicLibraries/AirTransferTweak.dylib
cp "$DIR/AirTransferTweak.plist" /Library/MobileSubstrate/DynamicLibraries/AirTransferTweak.plist
cp "$DIR/AirTransferPhotos.dylib" /Library/MobileSubstrate/DynamicLibraries/AirTransferPhotos.dylib
cp "$DIR/AirTransferPhotos.plist" /Library/MobileSubstrate/DynamicLibraries/AirTransferPhotos.plist
chown root:wheel \
  /Library/MobileSubstrate/DynamicLibraries/AirTransferTweak.dylib \
  /Library/MobileSubstrate/DynamicLibraries/AirTransferTweak.plist \
  /Library/MobileSubstrate/DynamicLibraries/AirTransferPhotos.dylib \
  /Library/MobileSubstrate/DynamicLibraries/AirTransferPhotos.plist 2>/dev/null || true
chmod 0755 \
  /Library/MobileSubstrate/DynamicLibraries/AirTransferTweak.dylib \
  /Library/MobileSubstrate/DynamicLibraries/AirTransferPhotos.dylib
chmod 0644 \
  /Library/MobileSubstrate/DynamicLibraries/AirTransferTweak.plist \
  /Library/MobileSubstrate/DynamicLibraries/AirTransferPhotos.plist

echo "[5/7] Installing BulletinBoard plugin into /System/Library/BulletinBoardPlugins..."
mkdir -p /System/Library/BulletinBoardPlugins
for name in AirTransferBulletin AirTransferVideosBulletin; do
  target="/System/Library/BulletinBoardPlugins/$name.bundle"
  mkdir -p "$target"
  cp "$DIR/$name.bundle/$name" "$target/$name"
  cp "$DIR/$name.bundle/Info.plist" "$target/Info.plist"
  chown -R root:wheel "$target" 2>/dev/null || true
  chmod 0755 "$target" "$target/$name"
  chmod 0644 "$target/Info.plist"
done

echo "[6/7] Installing LaunchDaemon /Library/LaunchDaemons/com.airtransfer7.daemon.plist..."
mkdir -p /Library/LaunchDaemons
cp "$DIR/com.airtransfer7.daemon.plist" /Library/LaunchDaemons/com.airtransfer7.daemon.plist
chown root:wheel /Library/LaunchDaemons/com.airtransfer7.daemon.plist 2>/dev/null || true
chmod 0644 /Library/LaunchDaemons/com.airtransfer7.daemon.plist

launchctl unload /Library/LaunchDaemons/com.airtransfer7.daemon.plist 2>/dev/null || true
launchctl load -w /Library/LaunchDaemons/com.airtransfer7.daemon.plist

echo "[7/7] Refreshing icon cache and restarting assetsd / MobileSlideShow / Videos / SpringBoard..."
if command -v su >/dev/null 2>&1; then
  su mobile -c uicache 2>/dev/null || uicache 2>/dev/null || true
else
  uicache 2>/dev/null || true
fi
killall -9 assetsd 2>/dev/null || true
killall -9 MobileSlideShow 2>/dev/null || true
killall -9 Videos 2>/dev/null || true
killall -9 SpringBoard 2>/dev/null || true

echo "AirTransfer7.app + airtransfer7d + AirTransferTweak + AirTransferPhotos + Photos and Videos bulletin providers installed successfully."
EOF
chmod 0755 "$daemon_stage/install.sh"

# Assemble Payload/AirTransfer7.app (also embedding daemon/ + tweak/ inside AirTransfer7.app so AirTransfer7.ipa is 100% self-contained)
mkdir -p Payload
cp -R "$app" Payload/
rm -rf Payload/AirTransfer7.app/*.dSYM
cp -R Resources/. Payload/AirTransfer7.app/
mkdir -p Payload/AirTransfer7.app/daemon
cp \
  "$daemon_stage/airtransfer7d" \
  "$daemon_stage/AirTransferTweak.dylib" \
  "$daemon_stage/AirTransferTweak.plist" \
  "$daemon_stage/AirTransferPhotos.dylib" \
  "$daemon_stage/AirTransferPhotos.plist" \
  "$daemon_stage/com.airtransfer7.daemon.plist" \
  "$daemon_stage/bundle.js" \
  "$daemon_stage/install.sh" \
  Payload/AirTransfer7.app/daemon/
cp -R "$daemon_stage/AirTransferBulletin.bundle" Payload/AirTransfer7.app/daemon/AirTransferBulletin.bundle
cp -R "$daemon_stage/AirTransferVideosBulletin.bundle" Payload/AirTransfer7.app/daemon/AirTransferVideosBulletin.bundle
chmod 0755 \
  Payload/AirTransfer7.app/AirTransfer7 \
  Payload/AirTransfer7.app/daemon/airtransfer7d \
  Payload/AirTransfer7.app/daemon/AirTransferTweak.dylib \
  Payload/AirTransfer7.app/daemon/AirTransferPhotos.dylib \
  Payload/AirTransfer7.app/daemon/install.sh \
  Payload/AirTransfer7.app/daemon/AirTransferVideosBulletin.bundle \
  Payload/AirTransfer7.app/daemon/AirTransferBulletin.bundle \
  Payload/AirTransfer7.app/daemon/AirTransferVideosBulletin.bundle/AirTransferVideosBulletin \
  Payload/AirTransfer7.app/daemon/AirTransferBulletin.bundle/AirTransferBulletin
chmod 0644 \
  Payload/AirTransfer7.app/daemon/AirTransferTweak.plist \
  Payload/AirTransfer7.app/daemon/AirTransferPhotos.plist \
  Payload/AirTransfer7.app/daemon/AirTransferVideosBulletin.bundle/Info.plist \
  Payload/AirTransfer7.app/daemon/AirTransferBulletin.bundle/Info.plist
ldid -S Payload/AirTransfer7.app/AirTransfer7

mkdir -p "$project/dist"
rm -rf "$project/dist/ios7-daemon" "$project/dist/reg" "$project/dist/AirTransfer7.ipa"

if command -v zip >/dev/null 2>&1; then
  zip -qry "$work/AirTransfer7.ipa" Payload
else
  python3 -m zipfile -c "$work/AirTransfer7.ipa" Payload
fi
cp "$work/AirTransfer7.ipa" "$project/dist/AirTransfer7.ipa"

# Build flat iOS 7 Cydia-compatible .deb directly in dist/ (no subdirectories in dist/)
if command -v dpkg-deb >/dev/null 2>&1; then
  debroot="$work/debroot"
  mkdir -p \
    "$debroot/DEBIAN" \
    "$debroot/Applications" \
    "$debroot/usr/local/bin" \
    "$debroot/Library/LaunchDaemons" \
    "$debroot/Library/MobileSubstrate/DynamicLibraries" \
    "$debroot/System/Library/BulletinBoardPlugins" \
    "$debroot/var/mobile/Library/AirTransfer7"

  cp -R "$app" "$debroot/Applications/AirTransfer7.app"
  rm -rf "$debroot/Applications/AirTransfer7.app"/*.dSYM
  cp -R Resources/. "$debroot/Applications/AirTransfer7.app/"
  ldid -S "$debroot/Applications/AirTransfer7.app/AirTransfer7"
  cp "$daemon_stage/airtransfer7d" "$debroot/usr/local/bin/airtransfer7d"
  cp "$daemon_stage/AirTransferTweak.dylib" "$debroot/Library/MobileSubstrate/DynamicLibraries/AirTransferTweak.dylib"
  cp "$daemon_stage/AirTransferTweak.plist" "$debroot/Library/MobileSubstrate/DynamicLibraries/AirTransferTweak.plist"
  cp "$daemon_stage/AirTransferPhotos.dylib" "$debroot/Library/MobileSubstrate/DynamicLibraries/AirTransferPhotos.dylib"
  cp "$daemon_stage/AirTransferPhotos.plist" "$debroot/Library/MobileSubstrate/DynamicLibraries/AirTransferPhotos.plist"
  cp -R "$daemon_stage/AirTransferBulletin.bundle" "$debroot/System/Library/BulletinBoardPlugins/AirTransferBulletin.bundle"
  cp -R "$daemon_stage/AirTransferVideosBulletin.bundle" "$debroot/System/Library/BulletinBoardPlugins/AirTransferVideosBulletin.bundle"
  cp "$daemon_stage/com.airtransfer7.daemon.plist" "$debroot/Library/LaunchDaemons/com.airtransfer7.daemon.plist"
  cp "$daemon_stage/bundle.js" "$debroot/var/mobile/Library/AirTransfer7/bundle.js"

  chmod 0755 \
    "$debroot/DEBIAN" \
    "$debroot/usr/local/bin/airtransfer7d" \
    "$debroot/Applications/AirTransfer7.app/AirTransfer7" \
    "$debroot/Library/MobileSubstrate/DynamicLibraries/AirTransferTweak.dylib" \
    "$debroot/Library/MobileSubstrate/DynamicLibraries/AirTransferPhotos.dylib" \
    "$debroot/System/Library/BulletinBoardPlugins/AirTransferVideosBulletin.bundle" \
    "$debroot/System/Library/BulletinBoardPlugins/AirTransferBulletin.bundle" \
    "$debroot/System/Library/BulletinBoardPlugins/AirTransferVideosBulletin.bundle/AirTransferVideosBulletin" \
    "$debroot/System/Library/BulletinBoardPlugins/AirTransferBulletin.bundle/AirTransferBulletin"
  chmod 0644 \
    "$debroot/Library/LaunchDaemons/com.airtransfer7.daemon.plist" \
    "$debroot/Library/MobileSubstrate/DynamicLibraries/AirTransferTweak.plist" \
    "$debroot/Library/MobileSubstrate/DynamicLibraries/AirTransferPhotos.plist" \
    "$debroot/System/Library/BulletinBoardPlugins/AirTransferVideosBulletin.bundle/Info.plist" \
    "$debroot/System/Library/BulletinBoardPlugins/AirTransferBulletin.bundle/Info.plist" \
    "$debroot/var/mobile/Library/AirTransfer7/bundle.js"

  cat > "$debroot/DEBIAN/control" << 'EOF'
Package: com.local.airtransfer7
Name: AirTransfer7
Version: 1.0.0
Architecture: iphoneos-arm
Description: Headless iOS 7 Picture & Video Transfer
Maintainer: AirTransfer7
Author: AirTransfer7
Section: Utilities
Conflicts: com.local.transfer
Depends: firmware (>= 7.0), mobilesubstrate
EOF

  cat > "$debroot/DEBIAN/postinst" << 'EOF'
#!/bin/sh
set -e
# Seamless migration from legacy jsc_daemon installs
launchctl unload /Library/LaunchDaemons/com.local.jscdaemon.plist 2>/dev/null || true
rm -f /Library/LaunchDaemons/com.local.jscdaemon.plist /usr/local/bin/jsc_daemon
killall -9 jsc_daemon 2>/dev/null || true

mkdir -p /var/mobile/Library/AirTransfer7 /var/mobile/Library/AirTransfer7/inbox /var/mobile/Library/AirTransfer7/video_queue /var/mobile/Library/AirTransfer7/cache /var/mobile/Library/AirTransfer7/notify_queue /var/mobile/Media/PhotoData/AirTransfer7IPC
if [ ! -f /var/mobile/Library/AirTransfer7/.state ]; then
  printf "0" > /var/mobile/Library/AirTransfer7/.state
fi
chown -R mobile:mobile /var/mobile/Library/AirTransfer7 /var/mobile/Media/PhotoData/AirTransfer7IPC 2>/dev/null || true
chmod 0755 /var/mobile/Library/AirTransfer7 /var/mobile/Library/AirTransfer7/inbox /var/mobile/Library/AirTransfer7/video_queue /var/mobile/Library/AirTransfer7/cache /var/mobile/Library/AirTransfer7/notify_queue /var/mobile/Media/PhotoData/AirTransfer7IPC
if command -v sqlite3 >/dev/null 2>&1 && [ -f /var/mobile/Library/TCC/TCC.db ]; then
  sqlite3 /var/mobile/Library/TCC/TCC.db \
    "INSERT OR REPLACE INTO access (service, client, client_type, allowed, prompt_count) VALUES ('kTCCServicePhotos', 'com.airtransfer7.daemon', 0, 1, 1);" \
    2>/dev/null || true
fi
chown root:wheel \
  /Library/LaunchDaemons/com.airtransfer7.daemon.plist \
  /usr/local/bin/airtransfer7d \
  /Library/MobileSubstrate/DynamicLibraries/AirTransferTweak.dylib \
  /Library/MobileSubstrate/DynamicLibraries/AirTransferTweak.plist \
  /Library/MobileSubstrate/DynamicLibraries/AirTransferPhotos.dylib \
  /Library/MobileSubstrate/DynamicLibraries/AirTransferPhotos.plist 2>/dev/null || true
chown -R root:wheel /Applications/AirTransfer7.app /System/Library/BulletinBoardPlugins/AirTransferBulletin.bundle /System/Library/BulletinBoardPlugins/AirTransferVideosBulletin.bundle 2>/dev/null || true
chmod 0644 \
  /Library/LaunchDaemons/com.airtransfer7.daemon.plist \
  /Library/MobileSubstrate/DynamicLibraries/AirTransferTweak.plist \
  /Library/MobileSubstrate/DynamicLibraries/AirTransferPhotos.plist \
  /System/Library/BulletinBoardPlugins/AirTransferVideosBulletin.bundle/Info.plist \
  /System/Library/BulletinBoardPlugins/AirTransferBulletin.bundle/Info.plist
chmod 0755 \
  /usr/local/bin/airtransfer7d \
  /Applications/AirTransfer7.app/AirTransfer7 \
  /Library/MobileSubstrate/DynamicLibraries/AirTransferTweak.dylib \
  /Library/MobileSubstrate/DynamicLibraries/AirTransferPhotos.dylib \
  /System/Library/BulletinBoardPlugins/AirTransferVideosBulletin.bundle \
  /System/Library/BulletinBoardPlugins/AirTransferBulletin.bundle \
  /System/Library/BulletinBoardPlugins/AirTransferVideosBulletin.bundle/AirTransferVideosBulletin \
  /System/Library/BulletinBoardPlugins/AirTransferBulletin.bundle/AirTransferBulletin
launchctl unload /Library/LaunchDaemons/com.airtransfer7.daemon.plist 2>/dev/null || true
launchctl load -w /Library/LaunchDaemons/com.airtransfer7.daemon.plist 2>/dev/null || true
su mobile -c uicache 2>/dev/null || uicache 2>/dev/null || true
killall -9 assetsd 2>/dev/null || true
killall -9 MobileSlideShow 2>/dev/null || true
killall -9 Videos 2>/dev/null || true
if [ -z "${CYDIA:-}" ]; then
  killall -9 SpringBoard 2>/dev/null || true
fi
exit 0
EOF

  cat > "$debroot/DEBIAN/prerm" << 'EOF'
#!/bin/sh
set -e
launchctl unload /Library/LaunchDaemons/com.airtransfer7.daemon.plist 2>/dev/null || true
launchctl unload /Library/LaunchDaemons/com.local.jscdaemon.plist 2>/dev/null || true
exit 0
EOF

  chmod 0755 "$debroot/DEBIAN/postinst" "$debroot/DEBIAN/prerm"
  chmod 0644 "$debroot/DEBIAN/control"

  deb_name="com.local.airtransfer7_1.0.0_iphoneos-arm.deb"
  if dpkg-deb --help 2>&1 | grep -q -- "--root-owner-group"; then
    dpkg-deb --root-owner-group -Zgzip -b "$debroot" "$project/dist/$deb_name" >/dev/null
  elif command -v fakeroot >/dev/null 2>&1; then
    fakeroot dpkg-deb -Zgzip -b "$debroot" "$project/dist/$deb_name" >/dev/null
  else
    dpkg-deb -Zgzip -b "$debroot" "$project/dist/$deb_name" >/dev/null
  fi
fi

echo "Built flat iOS 7 deliverables in $project/dist:"
ls -lh "$project/dist/AirTransfer7.ipa"
