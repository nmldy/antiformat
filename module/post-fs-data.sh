#!/system/bin/sh
# 早期阶段先把分区锁上（此时 cmd notification 可能不可用，仅上锁）
MODDIR=${0%/*}
sh "$MODDIR/bin/antiformat" lock >/dev/null 2>&1 &
