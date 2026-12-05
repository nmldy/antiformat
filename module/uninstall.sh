#!/system/bin/sh
# AntiFormat — uninstall.sh
# 关键约束：不能调用 $MODDIR/bin/antiformat。
# APatch 在卸载时会先把模块目录移走再执行本脚本，此时 bin/ 已经不存在；
# 旧版依赖它来 unlock，结果分区永久只读、只能重刷系统。
# 因此这里全部自带：停进程、解 immutable、按 devmap 逐个 setrw。

MODDIR=${0%/*}
case "$MODDIR" in
  /data/adb/modules/*) ;;
  *) MODDIR=/data/adb/modules/antiformat ;;
esac
AFD=/data/adb/antiformat
DM=$AFD/devmap
BLK=/system/bin/blockdev
ST=$AFD/uninstall.state

mkdir -p "$AFD" 2>/dev/null

# ---- 1. 停进程：按完整 cmdline 精确匹配 ----
# 旧版用 *antiformat*guard* 模糊匹配，会把正在执行卸载的父 shell（命令行里
# 带 uninstall.sh 路径）一起 kill -9，脚本中断、分区留在只读状态。
for d in /proc/[0-9]*; do
  pid=${d#/proc/}
  [ "$pid" = "$$" ] && continue
  [ "$pid" = "1" ] && continue
  { read -r _ < "$d/comm"; } 2>/dev/null
  cl=$(tr '\000' ' ' < "$d/cmdline" 2>/dev/null)
  [ -n "$cl" ] || continue
  case "$cl" in
    *"/antiformat guard "*|*"/antiformat guard"|*"/antiformat watchdog "*|*"/antiformat watchdog"|*"/antiformat watchdog2 "*|*"/antiformat watchdog2")
      kill -9 "$pid" 2>/dev/null
      ;;
  esac
done
sleep 1

# ---- 2. 解除不可变属性 ----
for f in "$MODDIR/bin/antiformat" "$MODDIR/bin/af-sentinel" \
         "$MODDIR/config/partitions.conf" "$MODDIR/module.prop" \
         "$MODDIR/service.sh" "$MODDIR/post-fs-data.sh"; do
  [ -e "$f" ] || continue
  chattr -i "$f" 2>/dev/null
done

# ---- 3. 按 devmap 恢复读写 ----
# devmap 是 guard 在 setro 成功时逐条追加的 "设备名 分区名"，比重新遍历
# by-name 更可靠：卸载时配置可能已被删，只有它能还原“当初锁了哪些”。
rem=0
if [ -f "$DM" ]; then
  : > "$DM.remain"
  while read -r d p; do
    [ -n "$p" ] || continue
    "$BLK" --setrw "/dev/block/by-name/$p" 2>/dev/null
    r=$(cat "/sys/class/block/$d/ro" 2>/dev/null)
    if [ "$r" = "1" ]; then
      rem=$((rem + 1))
      echo "$d $p" >> "$DM.remain"
    fi
  done < "$DM"
fi

# ---- 4. 收尾 ----
if [ "$rem" -gt 0 ]; then
  # 还有分区没恢复：保留 devmap 供手动处理，不要骗用户“已清理干净”
  mv -f "$DM.remain" "$DM" 2>/dev/null
  {
    echo "remain=$rem"
    echo "next: blockdev --setrw /dev/block/by-name/<分区>"
    echo "map:  $DM"
  } > "$ST"
else
  rm -f "$DM.remain" "$DM" "$AFD"/*.pid "$AFD"/stop "$AFD"/watchdog.on 2>/dev/null
  rm -rf "$AFD" 2>/dev/null
fi

exit 0
