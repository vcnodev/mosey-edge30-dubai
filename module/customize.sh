# Magisk module installer. Magisk has already extracted the files and set 0755/0644 defaults.
[ "$(cat /proc/version)" = "$(cat $MODPATH/bridge/kernel.txt)" ] ||
  abort "! This build is for another kernel. Rebuild the Wi-Fi driver for yours."

[ -f $MODPATH/system/vendor/bin/mosey_server ] ||
  abort "! Not a complete module. Build it with module/assemble.sh from your own Mosey module."

V=$MODPATH/system/vendor
set_perm_recursive $V 0 0 0755 0644 u:object_r:vendor_file:s0
set_perm_recursive $V/etc 0 2000 0755 0644 u:object_r:vendor_configs_file:s0
set_perm $V/bin/mosey_server 0 0 0755
set_perm $V/bin/sqlite3_mosey 0 0 0755
set_perm $V/lib64/libmosey_daemon_ffi.so 0 0 0644
set_perm $V/lib/modules/wonder_mosey.ko 0 0 0644
set_perm $MODPATH/bridge/mosey_bridge 0 0 0755
set_perm $MODPATH/bridge/monif 0 0 0755

ui_print "- Reboot, then just open Quick Share. The Action button switches this off and on."
ui_print "- Wi-Fi is disconnected while Quick Share is open."
