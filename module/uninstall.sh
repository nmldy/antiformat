#!/system/bin/sh
# 卸载时停止守护并恢复分区可写，避免留下锁死的分区
/system/bin/chattr -R -i /data/adb/modules/antiformat 2>/dev/null
MODDIR=${0%/*}
sh "$MODDIR/bin/antiformat" stop >/dev/null 2>&1
sh "$MODDIR/bin/antiformat" unlock >/dev/null 2>&1
rm -rf /data/adb/antiformat
