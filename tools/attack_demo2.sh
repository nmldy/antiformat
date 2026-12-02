#!/system/bin/sh
# AntiFormat 拦截演示 v2（真实分区，安全目标：未挂载的 bk31 备份区）
# 需要 root 运行
A=/data/adb/modules/antiformat/bin/antiformat
CONF=/data/adb/modules/antiformat/config/partitions.conf
L=/dev/block/by-name/bk31
D=$(basename $(readlink -f $L))

restart_guard() {
  sha256sum $CONF 2>/dev/null | cut -d' ' -f1 > /data/adb/antiformat/conf.sha
  sh $A stop >/dev/null 2>&1
  sleep 1
  for p in $(ps -A | grep 'antiformat guard' | grep -v grep | awk '{print $1}'); do kill -9 $p 2>/dev/null; done
  rm -f /data/adb/antiformat/guard.pid
  sh $A start >/dev/null 2>&1
  sleep 3
}

echo "=== 1. 把 bk31 注册进保护名单 ==="
grep -q '^bk31$' $CONF || echo "bk31" >> $CONF
restart_guard
echo "目标分区 : $L ($D)"
echo "守护 PID : $(cat /data/adb/antiformat/guard.pid 2>/dev/null)"
echo "分区只读 : $(cat /sys/class/block/$D/ro)"
echo "当前拦截 : $(cat /data/adb/antiformat/violations.count)"

echo ""
echo "=== 2. 发起攻击：解锁 + 打开写句柄 + 写数据 ==="
V0=$(cat /data/adb/antiformat/violations.count)
sh -c "blockdev --setrw $L; exec 3<>$L; printf EVIL >&3 2>/dev/null; sleep 30" >/dev/null 2>&1 &
ATK=$!
echo "攻击进程 PID=$ATK"

caught=0
i=1
while [ $i -le 15 ]; do
  sleep 1
  if ! kill -0 $ATK 2>/dev/null; then
    echo "--> 第 ${i} 秒：攻击进程已被守护终止"
    caught=1
    break
  fi
  i=$((i + 1))
done
[ $caught -eq 0 ] && echo "--> 15 秒内未被终止"

echo ""
echo "=== 3. 结果 ==="
echo "分区只读 : $(cat /sys/class/block/$D/ro)   （应为 1）"
echo "拦截计数 : $V0 -> $(cat /data/adb/antiformat/violations.count)"
echo "事件记录 :"
grep -E 'write_blocked|ro_reverted|sector_growth' /data/adb/antiformat/events.log | tail -3

echo ""
echo "=== 4. 清理：恢复 bk31 内容并解除锁定 ==="
/system/bin/blockdev --setrw $L 2>/dev/null
dd if=/dev/zero of=$L bs=512 count=1 conv=notrunc 2>/dev/null
sync
sed -i '/^bk31$/d' $CONF
restart_guard
echo "已完成：$(grep -o '"locked":[0-9]*,"total":[0-9]*' /data/adb/antiformat/status.json)"
echo "bk31 首 16 字节：$(dd if=$L bs=16 count=1 2>/dev/null | od -An -tx1 | head -1)"
