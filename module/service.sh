#!/system/bin/sh
# 开机后启动守护（需要开机时 root 可用，临时 root 场景下手动 start 即可）
MODDIR=${0%/*}

# --- MODDIR 兜底：$0 不含 '/' 时 ${0%/*} 会原样返回文件名 ---
case "$MODDIR" in
  "$0") MODDIR=. ;;
  "")   MODDIR=/ ;;
esac
case "$MODDIR" in
  /*) : ;;
  *)  MODDIR=$(cd "$MODDIR" 2>/dev/null && pwd) || MODDIR=/ ;;
esac

AF="$MODDIR/bin/antiformat"
LOG="$MODDIR/antiformat.log"          # 与 post-fs-data 共用，只追加，不截断
STATUS="$MODDIR/.antiformat.start.rc" # 守护启动结果，供排查/补通知

log() { printf '%s %s\n' "$(date '+%m-%d %H:%M:%S' 2>/dev/null)" "$*" >>"$LOG" 2>/dev/null; }

log "--- service.sh 进入 ---"

# 非 root 时不静默尝试：明确记录后退出，等方式与注释里的“手动 start”一致
uid=$(id -u 2>/dev/null)
if [ -n "$uid" ] && [ "$uid" != "0" ]; then
  log "非 root（uid=$uid），跳过自动启动"
  exit 0
fi

[ -f "$AF" ] || { log "FATAL: $AF 不存在，跳过启动"; exit 0; }

# 8s 是“最早启动时刻”，不是“确保就绪”；就绪不足由下面的重试兜底，
# 而不是把延时继续加大（加大只会拉长其他模块的初始化）。
sleep 8

(
  n=0
  while [ "$n" -lt 3 ]; do
    # 有执行权限就直接 exec（ELF 与带 shebang 的脚本都成立）；
    # `sh <ELF>` 会语法错误且被丢弃 = 静默失效，故仅作无权限时的回退。
    if [ -x "$AF" ]; then
      "$AF" start
    else
      log "WARN: $AF 无执行权限，回退 sh 解释执行"
      /system/bin/sh "$AF" start
    fi
    rc=$?
    [ "$rc" -eq 0 ] && { echo "$rc" >"$STATUS"; exit 0; }
    log "start 失败 rc=$rc（第 $((n+1)) 次）"
    n=$((n+1))
    [ "$n" -lt 3 ] && sleep 5
  done
  echo "$rc" >"$STATUS"
) >>"$LOG" 2>&1 &

log "start 已派发 pid=$!"
exit 0
