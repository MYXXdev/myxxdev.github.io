#!/bin/sh
# Final clean-up after a removal where the person chose to wipe. prerm copies this file out of the package (to a plain name) before dpkg
# deletes the package. Usage: wipe-tail.sh wipe-keep|wipe-all sync|later
#  sync  - run by prerm inside the package manager's progress screen. Fast: it looks only in the places MYbloXX® One. writes to, never
#          searches the whole phone, and never touches the package's own program files (those are still in use).
#  later - started detached by prerm. Waits until the package manager is done, purges the package record, then removes what dpkg left.
# It matches the names "mybloxx" and "myxxdev" and never touches the Photos library or Messages data. wipe-keep leaves the saved backups.
MODE="${1:-wipe-keep}"; PHASE="${2:-later}"
case "$MODE" in wipe-keep|wipe-all) ;; *) rm -f "$0"; exit 0 ;; esac
LOGF=/var/tmp/.mx-wipe.log
note() { echo "$(date 2>/dev/null) $*" >> "$LOGF" 2>/dev/null || :; }
PH=8
cover() { [ -n "${MBX_COVER:-}" ] && [ -x "$MBX_COVER" ] && "$MBX_COVER" uninstallcover "$PH" "$1" >/dev/null 2>&1 || :; }
# Progress: the sweep reports 80..99 (with a label for what it is clearing) in small steps (one per place it looks in) so the bar keeps moving. TOTAL is how many steps there are.
STEP=0; LASTP=0; TOTAL=1
tick() {
 STEP=$((STEP + ${1:-1})); [ "$STEP" -gt "$TOTAL" ] && STEP=$TOTAL
 P=$((80 + 19 * STEP / TOTAL))
 [ "$P" -gt "$LASTP" ] && { LASTP=$P; cover "$P"; note "step $STEP/$TOTAL ph $PH"; }
 return 0
}
note "start $MODE $PHASE pid $$"
# The phone's own files can be seen as /var/mobile or /rootfs/var/mobile depending on who is looking, so both are covered.
# MBX_WIPE_ROOTS is only set by tests.
MOBILE="${MBX_WIPE_MOBILE:-/var/mobile /rootfs/var/mobile}"
ROOTH="${MBX_WIPE_ROOT_HOME:-/var/root /rootfs/var/root}"
SYSTEM="${MBX_WIPE_SYSTEM:-/var/tmp /tmp /var/log /var/db /var/run /var/preferences /var/jb/var/run /var/jb/tmp /var/jb/var/log /rootfs/var/tmp /rootfs/tmp}"
PKG="${MBX_WIPE_PKG:-/usr/share /usr/sbin /usr/libexec /usr/lib /Library/LaunchDaemons /Library/MobileSubstrate/DynamicLibraries /Library/PreferenceLoader/Preferences /var/jb/usr/share /var/jb/usr/sbin /var/jb/usr/libexec /var/jb/Library/LaunchDaemons /var/jb/Library/MobileSubstrate/DynamicLibraries}"
# The jailbreak's own folder: on a hidden-root jailbreak it has a random name, so every place it can be is looked at. Only added for a real run.
if [ -z "${MBX_WIPE_MOBILE:-}" ] && [ -z "${MBX_WIPE_PKG:-}" ]; then
 for J in /var/containers/Bundle/Application/.jbroot-* /private/preboot/*/dopamine-*/procursus /private/preboot/*/*/procursus; do
  [ -d "$J" ] || continue
  MOBILE="$MOBILE $J/var/mobile"
  PKG="$PKG $J/usr/share $J/usr/sbin $J/usr/libexec $J/usr/lib $J/Library/LaunchDaemons $J/Library/MobileSubstrate/DynamicLibraries $J/Library/PreferenceLoader/Preferences $J/Library/PreferenceBundles $J/Library/ControlCenter/Bundles $J/var/log $J/var/tmp $J/tmp"
 done
fi
# hitall DIR DEPTH: like hit, but a folder named MYbloXXOne is removed too (the program folders of the package).
hitall() {
 [ -d "$1" ] || return 0
 find "$1" -maxdepth "$2" \( -name DCIM -o -name PhotoData -o -name dpkg -o -name 'File Provider Storage' -o -name 'Mobile Documents' \) -prune -o \
  \( -iname '*mybloxx*' -o -iname '*myxxdev*' \) -exec rm -rf {} + 2>/dev/null
 return 0
}
# hit DIR DEPTH: remove everything named like mybloxx or myxxdev up to DEPTH levels below DIR. dpkg's own records and the Photos library are skipped.
hit() {
 [ -d "$1" ] || return 0
 find "$1" -maxdepth "$2" \( -name DCIM -o -name PhotoData -o -name dpkg -o -name 'File Provider Storage' -o -name MYbloXXOne -o -name 'Mobile Documents' \) -prune -o \
  \( -iname '*mybloxx*' -o -iname '*myxxdev*' \) -exec rm -rf {} + 2>/dev/null
 return 0
}
# Folders of apps (the One. Unlock app and its group folders) are recognised by the identifier written in each folder.
containers() {
 # One search per kind of folder (not one per folder) - this used to be the slow part.
 for KIND in "$1"/Containers/Data/Application "$1"/Containers/Data/PluginKitPlugin "$1"/Containers/Shared/AppGroup; do
  if [ -d "$KIND" ]; then
   grep -l "mybloxx" "$KIND"/*/.com.apple.mobile_container_manager.metadata.plist 2>/dev/null | while IFS= read -r F; do rm -rf "$(dirname "$F")" 2>/dev/null; done
  fi
  tick 1
 done
 return 0
}
# Files MYbloXX® One. left inside other apps' own folders (the host apps, the system groups, the helper's network storage) are found by name, whoever owns the folder.
deep() {
 for M in $MOBILE; do [ -d "$M/Containers" ] && hit "$M/Containers" 8; done
 for M in /var/containers /rootfs/var/containers; do [ -d "$M/Shared" ] && hit "$M/Shared" 8; done
 return 0
}
state() {
 for DIR in "$1/Library/MYbloXXOne"; do
  [ -d "$DIR" ] || continue
  if [ "$MODE" = wipe-all ]; then rm -rf "$DIR" 2>/dev/null
  else
   for ITEM in "$DIR"/* "$DIR"/.[!.]*; do
    [ -e "$ITEM" ] || [ -L "$ITEM" ] || continue
    [ "$(basename "$ITEM")" = Backups ] && continue
    rm -rf "$ITEM" 2>/dev/null
   done
  fi
 done
 if [ "$MODE" = wipe-all ]; then
  for F in "$1"/Containers/Shared/AppGroup/*/"File Provider Storage"/MYbloXX*; do [ -e "$F" ] && rm -rf "$F" 2>/dev/null; done
 fi
 # Private storage folders go only when empty (everything was put back); one that still holds items is left alone.
 rm -f "$1/Media/PhotoData/.MBXPrivatePhotos/return.log" 2>/dev/null
 rmdir "$1/Library/Application Support/MBXPrivatePhotos" "$1/Media/PhotoData/.MBXPrivatePhotos" 2>/dev/null
 return 0
}
mobile_pass() {
 for M in $MOBILE; do
  [ -d "$M" ] || continue
  PH=10; state "$M"; tick 2
  hit "$M/Library" 1; tick 2
  for D in Preferences Caches Logs "Application Support" "Saved Application State" SpringBoard SplashBoard Cookies HTTPStorages WebKit; do
   case "$D" in SplashBoard) DEPTH=4 ;; Logs) DEPTH=3 ;; *) DEPTH=2 ;; esac
   case "$D" in Caches|Logs|"Saved Application State"|SplashBoard|HTTPStorages|WebKit|Cookies) PH=11 ;; *) PH=10 ;; esac
   hit "$M/Library/$D" "$DEPTH"; tick 3
  done
  PH=13; hit "$M/Media" 2; tick 3
  PH=12; containers "$M"
 done
 for R in $ROOTH; do hit "$R/Library" 1; for D in Preferences Caches Logs HTTPStorages "Saved Application State" WebKit Cookies "Application Support"; do hit "$R/Library/$D" 2; tick 1; done; done
PH=13
 for S in $SYSTEM; do hit "$S" 2; tick 2; done
 return 0
}
if [ "$PHASE" = sync ]; then
 NM=0; for M in $MOBILE; do [ -d "$M" ] && NM=$((NM + 1)); done
 NS=0; for S in $SYSTEM; do NS=$((NS + 1)); done
 TOTAL=$((NM * (2 + 2 + 9 * 3 + 3 + 3) + 3 + NS * 2 + 1))
 cover 80; mobile_pass; PH=14; cover 99
 note "sync done"
 exit 0
fi
# later: wait until the package manager is completely finished (it is still using the package's files until then).
if [ -z "${MBX_WIPE_NO_DPKG:-}" ]; then
 sleep 5
 I=0
 while [ "$I" -lt 90 ] && ps -axo comm= 2>/dev/null | grep -q '[d]pkg'; do I=$((I + 1)); sleep 2; done
 DPKG="${MBX_DPKG:-$(command -v dpkg 2>/dev/null)}"
 if [ -n "$DPKG" ]; then
  I=0
  while [ "$I" -lt 30 ]; do
   "$DPKG" --purge one.myxxdev.mybloxx >/dev/null 2>&1 && { note "purged"; break; }
   I=$((I + 1)); sleep 2
  done
 else
  note "no dpkg found"
 fi
fi
mobile_pass
# Nothing may still be running that could write a file back, then everything is swept twice.
for N in MYXXdev MBXPACServer MBXBlockedServer MBXNetGuard OneUnlock; do killall -9 "$N" >/dev/null 2>&1 || :; done
sleep 2
deep
for P in $PKG; do hitall "$P" 2; done
sleep 3
mobile_pass
deep
for P in $PKG; do [ -d "$P" ] && find "$P" -maxdepth 2 -type d -iname MYXXdev -empty -exec rmdir {} + 2>/dev/null; done
note "done"
rm -f "$0" "$LOGF"
exit 0
