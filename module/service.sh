#!/system/bin/sh
# AntiFormat — service.sh
# 契约：立即退出、不阻塞开机；守护的拉起交给后台子进程。
# APatch 与 Magisk 的差异：APatch 用 busybox ash 执行，PATH 里有 /data/adb/ap/bin，
# 但 service.sh 的执行时机比 Magisk 更早，/data 刚可写，直接 start 会失败。

MODDIR=${0%/*}
case "$MODDIR" in
  /data/adb/modules/*) ;;
  *) MODDIR=/data/adb/modules/antiformat ;;
esac
AF=$MODDIR/bin/antiformat
AFD=/data/adb/antiformat
LOG=$AFD/service.log
STATE=$AFD/service.state

mkdir -p "$AFD" 2>/dev/null

log() { echo "$(date '+%m-%d %H:%M:%S') $*" >>"$LOG" 2>/dev/null; }

[ "$(id -u 2>/dev/null)" = "0" ] || { log "skip: not root"; exit 0; }
[ -f "$AF" ] || { log "skip: missing $AF"; exit 0; }
[ -f "$MODDIR/disable" ] && { log "skip: module disabled"; exit 0; }

# service.log 自限，避免每次开机追加
if [ -f "$LOG" ]; then
  _sz=$(wc -c < "$LOG" 2>/dev/null)
  case "$_sz" in
    ''|*[!0-9]*) ;;
    *) [ "$_sz" -gt 262144 ] && { tail -c 65536 "$LOG" > "$LOG.t" 2>/dev/null && mv -f "$LOG.t" "$LOG" 2>/dev/null; } ;;
  esac
fi

(
  # 8s 是实测值：APatch 下 /data/adb 的挂载与 selinux 上下文在 5s 左右才稳定，
  # 更早 start 会因为读不到 by-name 而锁 0 个分区，然后被误判成“保护失败”。
  sleep 8
  i=0
  while [ "$i" -lt 3 ]; do
    if [ -x "$AF" ]; then
      "$AF" start >>"$LOG" 2>&1
    else
      /system/bin/sh "$AF" start >>"$LOG" 2>&1
    fi
    rc=$?
    if [ "$rc" -eq 0 ]; then
      echo "ok ts=$(date +%s) attempt=$i" >"$STATE"
      log "start ok attempt=$i"
      exit 0
    fi
    log "start failed rc=$rc attempt=$i"
    i=$((i + 1))
    sleep 5
  done
  echo "fail ts=$(date +%s)" >"$STATE"
  log "start gave up after 3 attempts"
) >/dev/null 2>&1 &

exit 0
