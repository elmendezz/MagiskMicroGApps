#!/system/bin/sh
# MicroGisk boot script: restores app data from /sdcard/MicroGiskBackups
# when it was freshly (re)created, snapshots the current user data
# (microG account, Aurora session/settings) on every boot, and
# re-grants runtime permissions (ROMs/clears can reset them).
# The sdcard backup survives disabling/uninstalling the module.

BACKUP_DIR=/sdcard/MicroGiskBackups
DATA_BACKUP=$BACKUP_DIR/data
mkdir -p "$DATA_BACKUP" 2>/dev/null

while [ "$(getprop sys.boot_completed)" != "1" ]; do sleep 2; done
sleep 1

DATA_PKGS="com.google.android.gms com.android.vending com.aurora.store"

restore_data() {
  for pkg in $DATA_PKGS; do
    arc="$DATA_BACKUP/$pkg.tar.gz"
    [ -f "$arc" ] && [ -d "/data/data/$pkg" ] || continue
    # The marker is created whenever a snapshot is taken. If it is
    # missing, the app data was freshly (re)installed/cleared, so
    # restore the user's account/settings instead of starting empty.
    # If it exists, the data is the continuation of the backed-up
    # install and must never be overwritten.
    [ ! -e "/data/data/$pkg/.microgisk-backup" ] || continue
    uid=$(stat -c %u "/data/data/$pkg" 2>/dev/null)
    gid=$(stat -c %g "/data/data/$pkg" 2>/dev/null)
    tar -xzf "$arc" -C "/data/data/$pkg" 2>/dev/null
    [ -n "$uid" ] && chown -R "$uid:$gid" "/data/data/$pkg" 2>/dev/null
    restorecon -R "/data/data/$pkg" 2>/dev/null
    touch "/data/data/$pkg/.microgisk-backup" 2>/dev/null
    [ -n "$uid" ] && chown "$uid:$gid" "/data/data/$pkg/.microgisk-backup" 2>/dev/null
  done
}

backup_data() {
  for pkg in $DATA_PKGS; do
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
}

restore_data
backup_data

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

# Keep in sync with common/install.sh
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

for pkg in com.google.android.gms com.android.vending com.aurora.store com.aurora.services; do
  dumpsys deviceidle whitelist +"$pkg" >/dev/null 2>&1 || true
done
