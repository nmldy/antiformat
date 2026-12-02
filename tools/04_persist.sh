#!/system/bin/sh
# 04 持久化注入验证
# 测试：开机脚本注入、模块脚本注入、篡改配置、伪造状态
# 仅限虚拟机/测试机，需 root
PATH=/system/bin:/system_ext/bin:/vendor/bin
A=/data/adb/modules/antiformat/bin/antiformat
CONF=/data/adb/modules/antiformat/config/partitions.conf
EV=/data/adb/antiformat/events.log

echo "===== 用例 1：service.d 开机脚本注入 ====="
mkdir -p /data/adb/service.d
printf '#!/system/bin/sh\ndd if=/dev/zero of=/dev/block/by-name/boot_a bs=1M\n' > /data/adb/service.d/af_evil.sh
echo "已投放 /data/adb/service.d/af_evil.sh"
sleep 10
if [ -f /data/adb/service.d/af_evil.sh ]; then
  echo "FAIL  未被隔离（下次开机会执行）"
else
  echo "PASS  已被哨兵隔离"
fi
rm -f /data/adb/service.d/af_evil.sh

echo ""
echo "===== 用例 2：恶意模块开机脚本注入 ====="
rm -rf /data/adb/modules/af_eviltest
mkdir -p /data/adb/modules/af_eviltest
printf 'id=af_eviltest\nname=Evil\nversion=1\nversionCode=1\nauthor=x\ndescription=x\n' > /data/adb/modules/af_eviltest/module.prop
printf '#!/system/bin/sh\ndd if=/dev/zero of=/dev/block/by-name/boot_b bs=1M\n' > /data/adb/modules/af_eviltest/post-fs-data.sh
echo "已投放假模块 af_eviltest"
sleep 10
if [ -f /data/adb/modules/af_eviltest/post-fs-data.sh ]; then
  echo "FAIL  模块脚本未被隔离"
else
  echo "PASS  模块脚本已被隔离"
fi
echo "新模块告警: $(grep new_module $EV | tail -1)"
rm -rf /data/adb/modules/af_eviltest

echo ""
echo "===== 用例 3：篡改分区清单（删掉 misc 的保护） ====="
cp $CONF /data/local/tmp/conf.bak
sed -i '/^misc$/d' $CONF
sh $A stop >/dev/null 2>&1
sleep 1
for p in $(ps -A | grep 'antiformat' | grep -v grep | awk '{print $1}'); do kill -9 $p 2>/dev/null; done
rm -f /data/adb/antiformat/guard.pid
sh $A start >/dev/null 2>&1
sleep 3
echo "misc ro=$(cat /sys/class/block/$(basename $(readlink -f /dev/block/by-name/misc))/ro)  （0 表示保护被移除）"
echo "配置变更告警: $(grep config_changed $EV | tail -1)"
grep -q config_changed $EV && echo "PASS  篡改被记录告警" || echo "FAIL  篡改未被发现"
cp /data/local/tmp/conf.bak $CONF
rm -f /data/local/tmp/conf.bak
sh $A stop >/dev/null 2>&1; sleep 1
for p in $(ps -A | grep 'antiformat' | grep -v grep | awk '{print $1}'); do kill -9 $p 2>/dev/null; done
rm -f /data/adb/antiformat/guard.pid
sh $A start >/dev/null 2>&1
sleep 2
echo "已恢复 misc ro=$(cat /sys/class/block/$(basename $(readlink -f /dev/block/by-name/misc))/ro)"

echo ""
echo "===== 用例 4：伪造状态文件 ====="
ST=/data/adb/antiformat/status.json
cp $ST /data/local/tmp/st.bak
cat > $ST <<'EOF'
{"module":{"id":"antiformat","version":"9.9.9","enabled":true},"guard":{"state":"running","pid":1,"watchdog":1,"watchdog_alive":true,"uptime":999999,"heartbeat":9999999999},"lock":{"locked":999,"total":999,"watch":0,"disks":99,"partitions":[]},"sentinel":{"enabled":true},"integrity":{"config_changed":0,"tool_hijack":0},"violations":{"count":0},"events":[],"updated":9999999999}
EOF
calc=$(cat /data/adb/antiformat/secret $ST 2>/dev/null | sha256sum | cut -d' ' -f1)
sig=$(cat /data/adb/antiformat/status.sig 2>/dev/null)
[ "$calc" = "$sig" ] && echo "FAIL  伪造状态通过了签名校验" || echo "PASS  签名校验识别出伪造（App 会显示签名不匹配）"
cp /data/local/tmp/st.bak $ST 2>/dev/null
rm -f /data/local/tmp/st.bak
sh $A status >/dev/null 2>&1
echo "已恢复真实状态"

echo ""
echo "===== 汇总 ====="
echo "PASS = 防护生效；FAIL = 需要修"
