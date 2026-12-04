# AntiFormat

Android 核心分区写入防护 —— 专治"格机"。

一个运行在 KernelSU / Magisk 上的模块，把手机的关键分区锁成只读，实时监控任何写入行为，发现可疑写入立即终止进程并通知。配套一个 WebView 状态面板。

**支持临时 root（未解锁 Bootloader）**。模块完全运行在 `/data/adb`，不修改任何系统分区。

---

## 它到底能做什么

### 1. 分区只读锁定（按规则自动分类）

不依赖硬编码清单——守护遍历 `/dev/block/by-name`，按分区名规则分三类：

**必锁（must）**：写坏必砖、且运行期不会被写

```
boot / boot_a / boot_b / init_boot* / vendor_boot* / dtbo* / vbmeta* / recovery*
lk / lk2* / md1img* / scp* / sspm* / mcupm* / gz* / tee* / tz* / xbl* / abl* / hyp* / aop* / devcfg* / qupfw*
proinfo* / seccfg* / nvdata* / nvram* / nvcfg* / persist* / modem* / efs* / md_udc*
misc* / cdt* / devinfo* / frp* / apdp* / dip
uefi* / uefisecapp* / featenabler* / mdtp* / shrm* / cpucp* / imagefv* / multiimg* / dsp* / bluetooth*
```

**可选（optional）**：系统运行期会写，默认关闭，可在 App 里手动启用

```
uefivarstore / secdata / storsec / keymaster* / keystore* / limits / mbnconfig
modemst* / fsg / bk* / qmcs / rtice / toolsfv
```

**排除（never）**：绝不锁

```
userdata / metadata / super / cache / logfs / oops / minidump / crash_history / dbg / ssd / fsc / ALIGN_*
```

同一份规则同时适配高通与天玑：`lk`、`md1img`、`scp`、`sspm`、`gz`、`proinfo`、`seccfg`、`nvdata`、`nvram` 都能识别；A-only 的 `boot` 和 A/B 的 `boot_a/boot_b` 也都能匹配。未知分区默认不锁。

配置文件 `partitions.conf` 只记录差异：`+name` 强制启用可选分区，`-name` 强制禁用默认分区，`@name` 只监测，`>name` 整盘设备。

### 2. 整盘只读（防"写满整个硬盘"）

除了分区，还会把 **6 个物理盘**（`sda`~`sdf`）整体设为只读。

这一条专门防 `dd if=/dev/zero of=/dev/block/sda` —— 那种攻击会连 GPT 分区表一起覆盖，分区锁完全不管用。

实测锁整盘**不会**影响分区的正常读写（`/data` 照常可写），因为内核里分区和整盘是两个独立的块设备。

### 3. 只监测不锁定的分区

- `metadata`（FBE 加密元数据，写坏要格式化才能开机）
- `super`（动态分区容器）
- `persist`（指纹/传感器校准）

这三个运行期会被系统正常写入（指纹识别、解锁），锁死会影响正常功能，所以只监测：**一旦有写入就告警并追查写入进程**。

### 4. 实时检测非法写入

- **0.5 秒**轮询所有受保护分区的只读标志，被人 `blockdev --setrw` 会立刻恢复并追查
- **1 秒**比对写扇区计数和 TRIM/discard 计数，只要有真实写入就记账
- 每 5 秒全量扫描一次 `/proc/*/fd`，找出以写模式打开受保护分区的进程

### 5. 拦截即终止

发现非法写入后：

1. 立刻把分区恢复只读
2. 定位持有写句柄的进程
3. `kill -9` 终止
4. 写入事件日志
5. 发通知（App 侧）

### 6. 三进程互保

`guard` + `watchdog` + `watchdog2` 三个进程互相拉起。实测同时杀掉两个，10 秒内全部恢复，且不会重复启动。

### 7. 模块文件不可变

对核心脚本和配置加 `chattr +i`，普通 `rm -rf` 删不掉。守护每约 10 秒检查一次，被 `chattr -i` 撤销会重新加上并告警。

（只锁文件不锁目录，保证 KernelSU 管理器能正常卸载。）

### 8. afctl —— 不依赖外部命令的底层控制

`afctl` 是一个 7KB 的 C 程序，直接 `ioctl(BLKROSET)` 锁定设备，完全不经过 `blockdev` 命令。守护启动时校验它的 sha256，被替换就回退系统命令并告警。

这一条专门防"在 PATH 里放假 blockdev 劫持防护工具"。

### 9. 系统目录劫持检测

检查 `/system/bin`、`/system_ext/bin`、关键工具文件是否被 `mount --bind` 覆盖。已排除小米/厂商的正常 overlay（`/system/app`、`/system/framework` 等），不误报。

### 10. 脚本哨兵

递归扫描 `/data/local/tmp`、`/sdcard/Download`、`/data/adb/service.d`、`/data/adb/post-fs-data.d`、`/data/adb/modules` 下最近 10 分钟修改过的文件，命中以下任一即隔离：

| 检测项 | 说明 |
|---|---|
| 明文特征 | `dd … /dev/block`、`mkfs`、`mke2fs`、`wipefs`、`blockdev --setrw`、`fastboot erase/flash`、`format … by-name` |
| Base64 | 解码后匹配，**最多递归 4 层**；解完仍是 Base64 长串直接判定可疑 |
| Hex 转义 | `\x64\x64...` 用 `printf %b` 还原后匹配 |
| 变量拼接 | 收集 `NAME=值` 赋值做字面展开后再匹配 |
| 动态解码执行 | `base64 -d \| sh`、`xxd -r \| sh`、`eval $(…)` |
| ELF 二进制 | 文件头 `7f 45 4c 46` 且带执行权限，出现在数据目录就隔离 |
| 模块开机脚本 | `/data/adb/modules/*/post-fs-data.sh`、`service.sh` 注入 |
| 新增模块 | 出现基线之外的新模块就告警 |

隔离动作：移动到 `quarantine/`、权限设 000、删除原文件、终止正在执行它的进程。

### 11. 状态签名

守护用 32 字节密钥对 `status.json` 做 `sha256` 签名，App 通过 su 读取密钥验证。伪造状态文件会被识破。

### 12. WebView 状态面板

- 一屏展示：运行状态、锁定数量、拦截次数、运行时长、设备信息、最近事件
- 禁止滚动（单页固定）
- 沉浸式，内容覆盖状态栏
- 开机自启，检测到模块生效就显示"保护已生效"
- 启动/停止保护按钮（通过 su 调 CLI）

---

## 临时 root 支持

这个模块**是为临时 root 场景设计的**，不需要解锁 Bootloader、不修改 boot 分区：

- 模块文件全部在 `/data/adb/modules/antiformat`，纯 userspace
- 通过 `blockdev --setro` 在**内存里**设置只读标志，不写任何系统分区
- 重启后内核标志复位，需要重新执行 `start`
- 临时 root 没有开机执行点，所以 `post-fs-data.sh` / `service.sh` 在临时 root 下不会自动跑
- App 会在开机后自动启动，并尝试用 su 拉起守护；root 不可用时显示"尚未启动"，等你重新拿到 root 后点一下即可

实测环境：Redmi Note 13 Pro 5G（garnet）、Android 16、KernelSU 3.3.1、未解锁 BL。

---

## 安装

### 模块

```sh
cp -a module/. /data/adb/modules/antiformat/
chmod 755 /data/adb/modules/antiformat/bin/*
sh /data/adb/modules/antiformat/bin/antiformat start
```

### App（可选）

```sh
cd app
sh build.sh          # 需要 Termux：JDK 17 + aapt2 + dx + apksigner
adb install build/AntiFormat.apk
```

首次打开会请求 KernelSU 的 root 授权，**必须允许**，否则自动启动和按钮都不可用。

---

## 使用

```sh
A=/data/adb/modules/antiformat/bin/antiformat

sh $A start       # 启动守护 + 看护
sh $A stop        # 停止（分区保持只读）
sh $A status      # 查看 JSON 状态
sh $A events 20   # 最近 20 条事件
sh $A lock        # 只上锁，不起守护
sh $A unlock       # 解除全部只读
sh $A sentinel off # 临时关闭脚本哨兵
sh $A selftest    # 自检只读机制
```

---

## 实测能拦住的攻击

在真机上用 loop 设备和备份分区做的验证：

| 攻击手法 | 结果 |
|---|---|
| `dd` 直接写分区 | 0 bytes，EPERM |
| `O_DIRECT` 直写 | 0 bytes，EPERM |
| `mknod` 自建同名设备节点 | 拒绝（同 bdev + SELinux） |
| `mmap` 映射写入 | 只读时 EIO |
| `BLKDISCARD` / `BLKZEROOUT` | EPERM |
| `blockdev --setrw` 后写入 | 0.5 秒内恢复只读并 `kill -9` |
| 预打开写句柄再上锁 | 内核每次 write 都查只读标志，写不进 |
| `dd` 写整盘覆盖 GPT | 0 bytes，EPERM |
| PATH 里放假 `blockdev` | 不被调用，且告警 |
| `kill -9` 守护 | 10 秒内被看护拉起 |
| 同时杀 guard + watchdog | 10 秒内恢复 |
| 恶意模块开机脚本 | 8 秒内隔离 |
| Base64 / Hex / 变量拼接 / ELF / 多层编码 | 隔离 |

## 配置完整性

分区清单 `partitions.conf` 的改动检测分三层：

1. **chattr +i**：清单文件不可变，普通 `rm` / `sed` 直接失败
2. **密钥签名**：`sha256(secret + conf)` 存入 `conf.sig`，双份保存（`/data/adb` 与 App 目录），每次启动比对
3. **硬编码核心分区**：`CORE_MUST` 里的 13 个分区（boot / vbmeta / dtbo / misc 等）写死在代码中，即使从清单删除也会被强制锁上

不同设备的分区差异由 `load_parts` 处理：清单里不存在的分区自动跳过，不会误锁也不会报错。

## 已知限制

- **毫秒级窗口**：`setrw` → 写入 → `setro` 如果压缩在一次 `dd` 里毫秒级完成，数据仍会落地，只能事后追责。纯用户态防护的物理上限。
- **内核态绕过**：`ksud insmod` 加载内核模块可以直接写块设备，用户态看不见。
- **`metadata` / `persist` 无法锁**：它们挂载为 ext4 读写，文件系统路径的写入绕开块设备只读检查，只能监测。
- **`userdata` 必须可写**。
- **重启后失效**：临时 root 场景下需要重新 `start`。
- **脚本哨兵会误伤**：你自己的刷机脚本如果放在扫描目录且含这些关键词，会被隔离。把哈希加进 `allowlist.sha` 或执行 `sentinel off`。

---

## 目录结构

```
module/                     KernelSU / Magisk 模块
├── module.prop
├── post-fs-data.sh         早期锁分区
├── service.sh              开机启动守护
├── uninstall.sh
├── bin/
│   ├── antiformat          核心：锁定 / 监测 / 追查 / 签名
│   └── af-sentinel         脚本哨兵
└── config/
    └── partitions.conf     保护清单（@=监测，>=整盘）

app/                        WebView 状态面板
├── AndroidManifest.xml
├── build.sh
├── assets/index.html
├── res/drawable/ic_launcher.xml
└── src/com/garnet/antiformat/

tools/                      攻击面验证脚本（仅限测试机）
├── afctl.c                 底层 ioctl 工具源码
├── 01_surface.sh           攻击面侦查
├── 02_write.sh             分区/整盘写入验证
├── 03_bypass.sh            绕过手法验证
└── 04_persist.sh           持久化注入验证
```

---

## 免责声明

本项目仅用于**保护自己的设备**和进行**授权的安全测试**。

`tools/` 下的脚本会在设备上尝试各种写入操作（都带备份和自动恢复），**请只在虚拟机或测试机上运行**，不要在生产设备上执行。

作者不对使用本项目造成的任何数据丢失或设备损坏负责。

## License

MIT
