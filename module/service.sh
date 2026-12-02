#!/system/bin/sh
# 开机后启动守护（需要开机时 root 可用，临时 root 场景下手动 start 即可）
MODDIR=${0%/*}
sleep 8
sh "$MODDIR/bin/antiformat" start >/dev/null 2>&1 &
