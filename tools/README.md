# AntiFormat 源码

## 目录结构

```
source/
├── module/                     # KernelSU 模块（部署到 /data/adb/modules/antiformat）
│   ├── module.prop             # 模块信息
│   ├── post-fs-data.sh         # 早期阶段锁分区
│   ├── service.sh              # 开机启动守护
│   ├── uninstall.sh            # 卸载时停止守护并解锁
│   ├── bin/
│   │   ├── antiformat          # 核心脚本：锁定 / 监测 / 追查 / 状态签名
│   │   └── af-sentinel         # 脚本哨兵：递归扫描可疑脚本并隔离
│   └── config/
│       └── partitions.conf     # 保护清单（`@` 前缀=只监测，`>` 前缀=整盘设备）
└── app/                        # WebView 状态面板
    ├── AndroidManifest.xml
    ├── build.sh                # 构建脚本（Termux 工具链）
    ├── assets/index.html       # 界面（单页、禁滑动、沉浸式）
    ├── res/drawable/ic_launcher.xml
    └── src/com/garnet/antiformat/
        ├── MainActivity.java   # WebView 容器 + JS 桥 + 签名校验
        ├── MonitorService.java # 前台服务：轮询状态并发告警
        └── BootReceiver.java   # 开机自启
```

## 部署模块

```sh
cp -a module/. /data/adb/modules/antiformat/
chmod 755 /data/adb/modules/antiformat/bin/*
sh /data/adb/modules/antiformat/bin/antiformat start
```

## 构建 App

需要 Termux 里的 JDK 17 + aapt2 + dx：

```sh
cd app
sh build.sh
# 产物: build/AntiFormat.apk
```

## 常用命令

```sh
A=/data/adb/modules/antiformat/bin/antiformat
sh $A start      # 启动守护 + 看护
sh $A stop       # 停止
sh $A status     # 查看 JSON 状态
sh $A events 20  # 最近事件
sh $A lock       # 只锁（不起守护）
sh $A unlock     # 全部解锁
sh $A sentinel off   # 临时关闭脚本哨兵
```

## 关键设计

- **锁定**：对 71 个核心分区 + 6 个整盘执行 `blockdev --setro`
- **监测**：`metadata`、`super`、`persist` 只告警不锁（运行期会被系统正常写）
- **追查**：0.5 秒轮询只读标志，1 秒比对写扇区/TRIM 扇区，命中即 `kill -9`
- **看护**：`watchdog` 进程发现守护消失会重新拉起
- **签名**：`sha256(secret + status.json)` 写入 `status.sig`，App 通过 su 读密钥校验
