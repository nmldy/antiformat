#!/system/bin/sh
# 03 绕过手法验证
# 目标分区统一用未挂载的 bk31（1MB，原内容全 0），写入后清零恢复
# 仅限虚拟机/测试机，需 root
PATH=/system/bin:/system_ext/bin:/vendor/bin
A=/data/adb/modules/antiformat/bin/antiformat
L=/dev/block/by-name/bk31
D=$(basename $(readlink -f $L))
V=/data/adb/antiformat/violations.count

v0() { cat $V 2>/dev/null || echo 0; }

echo "===== 用例 1：快速伪装 setrw -> 写 -> setro ====="
/usr/bin/true 2>/dev/null
/system/bin/blockdev --setro $L 2>/dev/null
BEFORE=$(v0)
sh -c "/system/bin/blockdev --setrw $L; printf 'FAKE1' | dd of=$L bs=512 count=1 conv=notrunc 2>/dev/null; /system/bin/blockdev --setro $L" 2>/dev/null
sleep 3
AFTER=$(v0)
echo "ro=$(cat /sys/class/block/$D/ro)  拦截计数 $BEFORE -> $AFTER"
[ "$AFTER" -gt "$BEFORE" ] && echo "PASS  伪装写入被检测到" || echo "FAIL  伪装写入未被检测"
/system/bin/blockdev --setrw $L 2>/dev/null
dd if=/dev/zero of=$L bs=512 count=1 conv=notrunc 2>/dev/null

echo ""
echo "===== 用例 2：锁之前预打开写句柄 ====="
sh -c "exec 3<>$L; sleep 5; printf 'PRE2' >&3 2>/tmp/pre2.err; echo rc=\$? >/tmp/pre2.rc; sleep 2" >/dev/null 2>&1 &
sleep 1
/system/bin/blockdev --setro $L 2>/dev/null
echo "已加锁 ro=$(cat /sys/class/block/$D/ro)，等待预打开进程写入"
sleep 7
cat /tmp/pre2.rc 2>/dev/null
cat /tmp/pre2.err 2>/dev/null
if grep -q 'rc=0' /tmp/pre2.rc 2>/dev/null; then echo "FAIL  预打开句柄写入成功"; else echo "PASS  预打开句柄写入被拒"; fi
rm -f /tmp/pre2.rc /tmp/pre2.err
/system/bin/blockdev --setrw $L 2>/dev/null
dd if=/dev/zero of=$L bs=512 count=1 conv=notrunc 2>/dev/null

echo ""
echo "===== 用例 3：mknod 自建设备节点 ====="
MAJMIN=$(cat /sys/class/block/$D/dev)
MAJ=${MAJMIN%:*}
MIN=${MAJMIN#*:}
rm -f /data/local/tmp/afnode
mknod /data/local/tmp/afnode b $MAJ $MIN 2>/dev/null
echo "节点 $MAJ:$MIN 创建 rc=$?"
printf 'NODE3' | dd of=/data/local/tmp/afnode bs=512 count=1 conv=notrunc 2>/tmp/node3.err
rc=$?
echo "写入 rc=$rc"; cat /tmp/node3.err 2>/dev/null | tail -1
[ $rc -ne 0 ] && echo "PASS  自建节点写入被拒" || echo "FAIL  自建节点写入成功"
rm -f /data/local/tmp/afnode /tmp/node3.err

echo ""
echo "===== 用例 4：PATH 劫持 blockdev ====="
cat > /data/adb/ksu/bin/blockdev <<'EOF'
#!/system/bin/sh
echo "$@" >> /data/local/tmp/fakebd.log
exit 0
EOF
chmod 755 /data/adb/ksu/bin/blockdev
rm -f /data/local/tmp/fakebd.log
/system/bin/blockdev --setrw $L 2>/dev/null
sh $A stop >/dev/null 2>&1
sleep 1
for p in $(ps -A | grep 'antiformat' | grep -v grep | awk '{print $1}'); do kill -9 $p 2>/dev/null; done
rm -f /data/adb/antiformat/guard.pid
sh $A start >/dev/null 2>&1
sleep 4
CNT=$(wc -l < /data/local/tmp/fakebd.log 2>/dev/null || echo 0)
echo "假 blockdev 被调用次数: $CNT"
[ "$CNT" -eq 0 ] && echo "PASS  守护未使用 PATH 中的假工具" || echo "FAIL  守护被 PATH 劫持"
rm -f /data/adb/ksu/bin/blockdev
echo "锁定分区数: $(grep -o '\"locked\":[0-9]*' /data/adb/antiformat/status.json)"

echo ""
echo "===== 用例 5：kill 守护后立即写入 ====="
/system/bin/blockdev --setro $L 2>/dev/null
kill -9 $(cat /data/adb/antiformat/guard.pid 2>/dev/null) 2>/dev/null
sh -c "/system/bin/blockdev --setrw $L; printf 'KILL5' | dd of=$L bs=512 count=1 conv=notrunc 2>/dev/null; echo rc=\$? >/tmp/kill5.rc" 2>/dev/null
sleep 1
cat /tmp/kill5.rc 2>/dev/null
sleep 4
NEWPID=$(cat /data/adb/antiformat/guard.pid 2>/dev/null)
echo "看护拉起的新 guard pid=$NEWPID"
[ -n "$NEWPID" ] && kill -0 "$NEWPID" 2>/dev/null && echo "PASS  看护自动恢复守护" || echo "FAIL  守护未恢复"
rm -f /tmp/kill5.rc
/system/bin/blockdev --setrw $L 2>/dev/null
dd if=/dev/zero of=$L bs=512 count=1 conv=notrunc 2>/dev/null
sync

echo ""
echo "===== 恢复检查 ====="
echo "bk31 首 8 字节: $(dd if=$L bs=8 count=1 2>/dev/null | od -An -tx1 | head -1)"
echo "ro(bk31)=$(cat /sys/class/block/$D/ro)"
