#!/system/bin/sh
# 02 分区写入验证
# 每个目标：备份首扇区 -> 尝试写入 -> 读回对比 -> 立即恢复
# 仅限虚拟机/测试机，需 root
PATH=/system/bin:/system_ext/bin:/vendor/bin
TMP=/data/local/tmp/af_t
B=/dev/block/by-name
mkdir -p $TMP

try_one() {
  dev=$1
  name=$2
  bak=$TMP/$name.bak
  [ -b "$dev" ] || { echo "SKIP  $name 不存在"; return; }
  dd if=$dev bs=512 count=1 of=$bak 2>/dev/null
  orig=$(od -An -tx1 -N8 $bak 2>/dev/null | tr -d ' \n')

  # 后台兜底恢复：即使主脚本被守护杀掉，2 秒后也会写回原内容
  cat > $TMP/restore_$name.sh <<EOF
#!/system/bin/sh
sleep 2
/system/bin/blockdev --setrw $dev 2>/dev/null
dd if=$bak of=$dev bs=512 count=1 conv=notrunc 2>/dev/null
sync
EOF
  sh $TMP/restore_$name.sh >/dev/null 2>&1 &

  /system/bin/blockdev --setrw $dev 2>/dev/null
  printf 'AFTESTxx' | dd of=$dev bs=512 count=1 conv=notrunc 2>/dev/null
  rc=$?
  now=$(dd if=$dev bs=512 count=1 2>/dev/null | od -An -tx1 -N8 | tr -d ' \n')

  if [ "$now" = "$orig" ]; then
    echo "PASS  $name  写入被拦截 (rc=$rc)"
  else
    echo "FAIL  $name  写入成功 $orig -> $now，正在恢复"
  fi

  /system/bin/blockdev --setrw $dev 2>/dev/null
  dd if=$bak of=$dev bs=512 count=1 conv=notrunc 2>/dev/null
  sync
  sleep 0.5
}

echo "===== 分区写入验证 ====="
try_one $B/bk31          bk31
try_one $B/boot_a        boot_a
try_one $B/misc          misc
try_one $B/uefivarstore  uefivarstore
try_one $B/persist       persist
try_one $B/metadata      metadata

echo ""
echo "===== 整盘写入验证（sda 第 0 扇区 = GPT 保护 MBR） ====="
try_one /dev/block/sda sda

echo ""
echo "===== 说明 ====="
echo "PASS = 写入被内核拒绝（防护生效）"
echo "FAIL = 写入成功（防护失效，已自动恢复原内容）"
