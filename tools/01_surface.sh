#!/system/bin/sh
# 01 攻击面侦查（只读，不写任何数据）
# 用途：看清哪些设备可写、哪些被锁、守护状态。需要 root。
PATH=/system/bin:/system_ext/bin:/vendor/bin

echo "===== 1. 物理整盘 ====="
for d in /dev/block/sd?; do
  [ -b "$d" ] || continue
  n=$(basename $d)
  echo "$n  ro=$(cat /sys/class/block/$n/ro 2>/dev/null)  size=$(blockdev --getsize64 $d 2>/dev/null)"
done

echo ""
echo "===== 2. 分区只读状态（按挂载/未挂载分组） ====="
mount | grep -E '/dev/block/(sd|dm)' | awk '{print $1" -> "$3" ("$6")"}'

echo ""
echo "===== 3. 未挂载可写分区（攻击者最爱的目标） ====="
for p in $(ls /dev/block/by-name); do
  t=$(readlink -f /dev/block/by-name/$p 2>/dev/null)
  [ -n "$t" ] || continue
  d=$(basename $t)
  ro=$(cat /sys/class/block/$d/ro 2>/dev/null)
  [ "$ro" = "0" ] || continue
  case "$(mount | grep -c "$t ")" in 0) echo "$p ($d) ro=0 未挂载";; esac
done

echo ""
echo "===== 4. 防护进程 ====="
ps -A 2>/dev/null | grep -E 'antiformat' | grep -v grep
echo "guard.pid = $(cat /data/adb/antiformat/guard.pid 2>/dev/null)"
echo "watchdog.pid = $(cat /data/adb/antiformat/watchdog.pid 2>/dev/null)"

echo ""
echo "===== 5. 状态摘要 ====="
grep -o '"lock":{[^}]*}' /data/adb/antiformat/status.json 2>/dev/null | head -c 200
echo ""
grep -o '"guard":{[^}]*}' /data/adb/antiformat/status.json 2>/dev/null

echo ""
echo "===== 6. 模块与哨兵 ====="
ls /data/adb/modules 2>/dev/null
echo "哨兵: $([ -f /data/adb/antiformat/sentinel.off ] && echo 关闭 || echo 开启)"
echo "白名单条目: $(wc -l < /data/adb/antiformat/allowlist.sha 2>/dev/null)"
