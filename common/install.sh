# MicroGisk install hook (sourced by MMT-Extended functions.sh during flashing).
# $MODPATH, $ARCH and $IS64BIT are provided by the installer.
# Goal: one universal ZIP for 32/64-bit devices - detect the arch here,
# extract the matching GmsCore native libs, install the APKs right away
# (they only become privileged system apps after the reboot), snapshot
# the user's app data (account/settings) to /sdcard/MicroGiskBackups
# when updating over an existing install, and warn about the reboot.

BACKUP_DIR=/sdcard/MicroGiskBackups

GMS_APK=$MODPATH/system/priv-app/GmsCore/GmsCore.apk
if [ -f "$GMS_APK" ]; then
  if $IS64BIT; then
    LIBDIR=arm64
    ABI=arm64-v8a
  else
    LIBDIR=arm
    ABI=armeabi-v7a
  fi
  ui_print "- Detected $ARCH device: extracting GmsCore libs ($ABI)..."
  mkdir -p "$MODPATH/system/priv-app/GmsCore/lib/$LIBDIR"
  unzip -j -o "$GMS_APK" "lib/$ABI/*.so" -d "$MODPATH/system/priv-app/GmsCore/lib/$LIBDIR" >/dev/null 2>&1 || \
    ui_print "  ! Could not extract GmsCore libs, continuing anyway"
fi

ui_print "- Installing bundled apps now (privileged after reboot)..."
for apk in $(find "$MODPATH/system" -name '*.apk' 2>/dev/null | sort); do
  ui_print "  Installing $(basename "$apk")..."
  pm install -r -d "$apk" >/dev/null 2>&1 || \
    ui_print "  ! Failed to install $(basename "$apk") now, it will appear after reboot"
done

grant_perms() {
  for line in "$@"; do
    pkg=${line%%:*}
    perms=${line#*:}
    pm path "$pkg" >/dev/null 2>&1 || continue
    for p in $perms; do
      pm grant "$pkg" "$p" 2>/dev/null || true
    done
  done
}

# Keep in sync with service.sh
grant_perms \
  "com.google.android.gms:android.permission.ACCESS_FINE_LOCATION android.permission.ACCESS_COARSE_LOCATION android.permission.ACCESS_BACKGROUND_LOCATION android.permission.READ_CONTACTS android.permission.WRITE_CONTACTS android.permission.READ_CALENDAR android.permission.WRITE_CALENDAR android.permission.READ_PHONE_STATE android.permission.READ_PHONE_NUMBERS android.permission.CALL_PHONE android.permission.BODY_SENSORS android.permission.BODY_SENSORS_BACKGROUND android.permission.ACTIVITY_RECOGNITION android.permission.RECORD_AUDIO android.permission.CAMERA android.permission.ACCESS_MEDIA_LOCATION android.permission.READ_EXTERNAL_STORAGE android.permission.WRITE_EXTERNAL_STORAGE android.permission.READ_MEDIA_IMAGES android.permission.READ_MEDIA_VIDEO android.permission.READ_MEDIA_AUDIO android.permission.POST_NOTIFICATIONS android.permission.BLUETOOTH_CONNECT android.permission.NEARBY_WIFI_DEVICES" \
  "com.android.vending:android.permission.POST_NOTIFICATIONS android.permission.READ_EXTERNAL_STORAGE" \
  "com.aurora.store:android.permission.POST_NOTIFICATIONS android.permission.READ_EXTERNAL_STORAGE android.permission.WRITE_EXTERNAL_STORAGE" \
  "com.aurora.services:android.permission.POST_NOTIFICATIONS" \
  "com.google.android.syncadapters.contacts:android.permission.READ_CONTACTS android.permission.WRITE_CONTACTS" \
  "com.google.android.syncadapters.calendar:android.permission.READ_CALENDAR android.permission.WRITE_CALENDAR" \
  "com.google.android.gsf:android.permission.POST_NOTIFICATIONS" \
  "inc.whew.android.fakegapps:android.permission.POST_NOTIFICATIONS"

for pkg in com.aurora.store com.aurora.services com.google.android.gms; do
  cmd appops set --package "$pkg" REQUEST_INSTALL_PACKAGES allow 2>/dev/null || \
    appops set "$pkg" REQUEST_INSTALL_PACKAGES allow 2>/dev/null || true
done

# Snapshot existing user data (microG account, Aurora session/settings).
# Skipped automatically when there is no data yet (fresh install), so a
# previous backup in /sdcard/MicroGiskBackups/data is never clobbered;
# service.sh restores it after the reboot if the data is freshly created.
DATA_BACKUP=$BACKUP_DIR/data
mkdir -p "$DATA_BACKUP" 2>/dev/null
for pkg in com.google.android.gms com.android.vending com.aurora.store; do
  [ -d "/data/data/$pkg" ] || continue
  subs=""
  for sub in databases shared_prefs files; do
    [ -d "/data/data/$pkg/$sub" ] || continue
    [ -n "$(find "/data/data/$pkg/$sub" -type f 2>/dev/null | head -n 1)" ] && subs="$subs $sub"
  done
  [ -n "$subs" ] || continue
  tmp="$DATA_BACKUP/$pkg.tar.gz.tmp"
  if tar -czf "$tmp" -C "/data/data/$pkg" $subs 2>/dev/null && mv -f "$tmp" "$DATA_BACKUP/$pkg.tar.gz"; then
    uid=$(stat -c %u "/data/data/$pkg" 2>/dev/null)
    gid=$(stat -c %g "/data/data/$pkg" 2>/dev/null)
    touch "/data/data/$pkg/.microgisk-backup" 2>/dev/null
    [ -n "$uid" ] && chown "$uid:$gid" "/data/data/$pkg/.microgisk-backup" 2>/dev/null
  fi
done

ui_print " "
ui_print "****************************************"
ui_print " MicroGisk installed!"
ui_print " Apps are already installed, but a"
ui_print " REBOOT IS REQUIRED to fully apply:"
ui_print "  - privileged (priv-app) permissions"
ui_print "  - signature spoofing hooks"
ui_print "  - auto-granted runtime permissions"
ui_print " Your account/app data is backed up in"
ui_print " /sdcard/MicroGiskBackups/data"
ui_print "****************************************"
ui_print " "
