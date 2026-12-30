#!/bin/bash
set -euo pipefail
SDK="$1"
ARCH=arm64e
CFLAGS="-arch $ARCH -isysroot $SDK -miphoneos-version-min=15.0 -O2 -fobjc-arc"
rm -rf build
mkdir -p build/root/Library/MobileSubstrate/DynamicLibraries \
  build/root/Library/PreferenceBundles/AutoLockSchedule.bundle \
  build/root/Library/PreferenceLoader/Preferences
clang $CFLAGS -dynamiclib Tweak.m -framework Foundation -o build/root/Library/MobileSubstrate/DynamicLibraries/AutoLockSchedule.dylib
cp AutoLockSchedule.plist build/root/Library/MobileSubstrate/DynamicLibraries/
clang $CFLAGS -dynamiclib prefs/ALSRootListController.m prefs/ALSValuePicker.m -framework Foundation -framework UIKit -framework CoreGraphics -framework QuartzCore -framework AudioToolbox -F"$SDK/System/Library/PrivateFrameworks" -framework Preferences -o build/root/Library/PreferenceBundles/AutoLockSchedule.bundle/AutoLockSchedule
cp prefs/Info.plist prefs/Root.plist prefs/icon.png prefs/icon@2x.png prefs/icon@3x.png build/root/Library/PreferenceBundles/AutoLockSchedule.bundle/
cp prefs/entry.plist build/root/Library/PreferenceLoader/Preferences/AutoLockSchedule.plist
codesign -f -s - build/root/Library/MobileSubstrate/DynamicLibraries/AutoLockSchedule.dylib
codesign -f -s - build/root/Library/PreferenceBundles/AutoLockSchedule.bundle/AutoLockSchedule
# 不留 _CodeSignature 目录（codesign 封 bundle 生成，二进制内嵌签名保留）
rm -rf build/root/Library/PreferenceBundles/AutoLockSchedule.bundle/_CodeSignature
find build/root -type d -exec chmod 755 {} +
# 验包断言：control 无空行、包内无 _CodeSignature、dylib 非空
! grep -q '^$' control
test ! -d build/root/Library/PreferenceBundles/AutoLockSchedule.bundle/_CodeSignature
test -s build/root/Library/MobileSubstrate/DynamicLibraries/AutoLockSchedule.dylib
VER=$(awk '/^Version:/{print $2; exit}' control)
bash scripts/pack-deb.sh build/root control "com.autolockschedule_${VER}_iphoneos-arm64e.deb"
ls -lh *.deb
