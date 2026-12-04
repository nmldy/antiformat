#!/system/bin/sh
# 早期阶段：先把分区锁上（此时 cmd notification 可能不可用，仅上锁）
MODDIR=${0%/*}

# --- MODDIR 兜底：$0 不含 '/' 时 ${0%/*} 会原样返回文件名，路径随之错位 ---
case "$MODDIR" in
  "$0") MODDIR=. ;;
  "")   MODDIR=/ ;;
esac
case "$MODDIR" in
  /*) : ;;
  *)  MODDIR=$(cd "$MODDIR" 2>/dev/null && pwd) || MODDIR=/ ;;
esac

AF="$MODDIR/bin/antiformat"
LOG="$MODDIR/antiformat.log"          # 前台仍无任何输出，诊断信息改落盘
STATUS="$MODDIR/.antiformat.lock.rc"  # 供后期 service.sh 取结果、补发通知

: >"$LOG" 2>/dev/null
log() { printf '%s %s\n' "$(date '+%m-%d %H:%M:%S' 2>/dev/null)" "$*" >>"$LOG" 2>/dev/null; }

[ -f "$AF" ] || { log "FATAL: $AF 不存在，跳过上锁"; exit 0; }

if [ -x "$AF" ]; then
  ( "$AF" lock; echo $? >"$STATUS" ) >>"$LOG" 2>&1 &
else
  # 仅未 chmod +x 的纯脚本才需要 sh 解释；ELF 走上面的直接 exec。
  # 否则 `sh <ELF>` 语法错误 + 输出被丢弃 = 静默失效。
  log "WARN: $AF 无执行权限，回退 sh 解释执行"
  ( /system/bin/sh "$AF" lock; echo $? >"$STATUS" ) >>"$LOG" 2>&1 &
fi

log "lock 已派发 pid=$!"
exit 0
