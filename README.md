# mumu-ad-free · MuMu 模拟器去广告

把 MuMu 模拟器里的广告清干净，**但保留游戏中心**——因为很多人还得靠它装软件。

> 实测环境：MuMu Player 6.8.11.0 / Android 15 (SDK 35) / KernelSU root
> 全部结论都跑过一遍，删掉的部分能一键还原。

---

## 清掉什么，留下什么

| | 项目 | 处理方式 |
|---|---|---|
| ✅ 清掉 | 开屏广告 | 清空 `imageManager.json` + 删缓存图 |
| ✅ 清掉 | 桌面广告块（4 类） | `pm disable` 四个 AppWidgetProvider |
| ✅ 清掉 | 广告块自动复活 | `pm disable` WidgetOperateReceiver |
| ✅ 清掉 | 桌面残留图标 | 从 Lawnchair `favorites` 表删除 |
| ✅ 清掉 | 右下角推广弹窗 | 清空 `programAds.json` + 删缓存图 |
| ✅ 清掉 | 顶部搜索栏 / 推荐条 | `setprop nemud.player_engine WOAPRO` |
| ✅ 清掉 | 悬浮窗广告能力 | `appops set SYSTEM_ALERT_WINDOW ignore` |
| ✅ 清掉 | **开机弹窗广告**（UU 加速器） | 关 `com.mumu.acc` 的悬浮窗 + 禁 `AccMsgReceiver` |
| ✅ 清掉 | 神策埋点 / 广告跳转 | hosts 拦截 2 个域名 |
| **❌ 保留** | **游戏中心（应用商店）** | 能打开、搜索、下载、安装 |
| **❌ 保留** | **应用下载通道** | 见下面「一个坑」 |

---

## 一个坑：别拦 CDN

我第一版把 `mumu-apk.fp.ps.netease.com` 也拉黑了，理由是「这域名只放广告图」。

**这是错的。**

`adb logcat | grep mumu-apk` 一跑就露馅——同一个域名同时扛三种活：

```
广告图     http://mumu-apk.fp.ps.netease.com/file/6af6e171...iAvwPAem07
应用图标   PkgData.mChannelIcon='http://mumu-apk.fp.ps.netease.com/file/654b3e22...05'
APK 下载   https://mumu-apk.fp.ps.netease.com/file/6881e52a.../attachment/xxx.apk
```

最后那条实测返回：

```
http=200  size=385617905  content-type=application/vnd.android.package-archive
```

385 MB 的安卓安装包。

拦了它，游戏中心里所有应用下不了、图标全空。所以本工具**只拦埋点域名**，CDN 一律不碰。广告靠清 json + 禁组件解决，不靠 hosts。

---

## 两个踩过的坑（都是我自己写出来的 bug）

### 坑 1：删广告块的 SQL 顺手把商店图标删了

第一版的清理语句是：

```sql
DELETE FROM favorites WHERE intent LIKE '%component=com.mumu.store%.MainActivity%';
```

本意是删「广告落地页图标」，结果**游戏中心自己的桌面图标就是这个 intent**：

```
#Intent;action=android.intent.action.MAIN;...component=com.mumu.store/.MainActivity;end
```

于是每次开机自愈都把商店图标一起删掉。症状很有迷惑性——

```
12-08 12:44:40.485  Launcher.IconCache: ... ComponentInfo{com.mumu.store/com.mumu.store.MainActivity}   ← 图标在
12-08 12:44:58      自愈脚本执行 am force-stop + DELETE
12-08 12:44:59.354  再加载时这一行消失                                                              ← 图标没了
```

**开机时图标先出现，几秒后自己消失**，看起来像商店被卸载了。

修法：只删 widget 行，用 `itemType=4 AND appWidgetProvider LIKE '$PKG/%'` 双重限定，绝不按 intent 删。apply 日志现在会打 `ad widgets removed: N, app icons kept`。

### 坑 2：禁了商店，开机还是弹广告

因为弹窗的根本不是商店。

`com.mumu.acc`（网易 UU 加速器）是 **`/system/priv-app` 预装**的独立包，界面上根本看不到它，却带着一条系统预授予的悬浮窗权限：

```
$ adb shell dumpsys package com.mumu.acc | grep SYSTEM_ALERT_WINDOW
      android.permission.SYSTEM_ALERT_WINDOW
      android.permission.SYSTEM_ALERT_WINDOW: granted=true
```

开机到 12:44:41 就被广播拉起来：

```
ActivityManager: Start proc 1760:com.mumu.acc/u0a18 for broadcast {com.mumu.acc/com.mumu.acc.AccMsgReceiver}
ActivityManager: Background started FGS: Allowed [callingPackage: com.mumu.acc; ...
                intent: Intent { cmp=com.mumu.acc/.AccService }; code:SYSTEM_ALERT_WINDOW_PERMISSION]
```

注意 `code:SYSTEM_ALERT_WINDOW_PERMISSION`——它就是拿这个权限起前台服务弹窗的。

所以脚本里单独加了一段处理 `com.mumu.acc`：`SYSTEM_ALERT_WINDOW` 设 ignore、禁 `AccMsgReceiver`、后台运行也设 ignore。**不动 `AccService` 本体**，游戏中心里手动开加速还能用。

---

## 用法

### Windows 侧（开屏广告 + 右下角弹窗）

```powershell
cd windows
.\去广告.bat
```

自动找 MuMu 安装目录，清理宿主机上的广告文件，最后连模拟器把 Android 侧也处理掉。

需要管理员权限的只有 hosts 那一步；不想提权就加 `-NoElevate`。

回滚：

```powershell
.\恢复.bat
```

### Android 侧（桌面广告 + 悬浮窗）

需要 root（KernelSU / Magisk）。

```bash
adb push android/mumu-ad-clean.sh /data/local/tmp/
adb shell su -c "sh /data/local/tmp/mumu-ad-clean.sh apply"
adb shell su -c "sh /data/local/tmp/mumu-ad-clean.sh status"
adb shell su -c "sh /data/local/tmp/mumu-ad-clean.sh revert"
```

### 开机自动跑

```bash
adb push android/mumu-ad-clean.sh /data/adb/
adb push android/99-mumu-ad-clean.sh /data/adb/service.d/
adb shell su -c "chmod 755 /data/adb/mumu-ad-clean.sh /data/adb/service.d/99-mumu-ad-clean.sh"
```

重启后 `service.d` 会在开机完成 + 12 秒延迟后自动 `apply`。

日志：`/data/local/tmp/mumu_ad_clean.log`

> **本机的 `service.d` 会把脚本跑两遍**（实测日志每行出现两次）。`apply` 幂等，跑两遍不会坏，但会白 force-stop 两次桌面、多删一轮 widget。所以 `99-mumu-ad-clean.sh` 里用 `mkdir` 的原子性做了单实例锁，第二个实例打印 `another instance is running (lock held), skip` 后直接退出。锁在 `trap EXIT` 里释放，陈旧锁（pid 已不存在）会自动回收。

---

## 为什么保留游戏中心

禁掉 `com.mumu.store` 当然最干净，但代价是：

- 装不了新应用（模拟器自带的应用很少）
- 装不了 APK（没有文件选择器入口）
- 有些游戏依赖商店的登录/更新组件

所以本项目走「保留功能、去掉弹窗」：商店照常能用，只是不能再往桌面塞广告块、不能再弹悬浮窗。

**实测**：屏蔽 `SYSTEM_ALERT_WINDOW` 后打开商店——

```
Status: ok   LaunchState: COLD   TotalTime: 507
mCurrentFocus=Window{... com.mumu.store/com.mumu.store.MainActivity}
```

界面正常，搜索、分类、下载都在。桌面 `favorites` 表里 `com.mumu.store` 条目 **0 条**。

---

## 会不会自己长回来

会，但只会长回广告块的位置，不会长回广告。

实测 `revert` 之后：

```
组件状态:  5 个全部 [enabled]
桌面残留:  launcher_4_7_6_1.db 剩 2 条广告块   ← 从 0 变回 2
```

这就是为什么必须一起禁 `WidgetOperateReceiver`——只禁四个 Provider 的话，这个广播接收器会在后台把广告块重新注册上来。

---

## 文件说明

```
mumu-ad-free/
├── android/
│   ├── mumu-ad-clean.sh         主脚本，支持 apply / revert / status
│   └── 99-mumu-ad-clean.sh      开机自愈入口，放 /data/adb/service.d/
├── windows/
│   ├── mumu-ads.ps1             宿主机清理 + 调用 Android 侧
│   ├── 去广告.bat               双击运行
│   └── 恢复.bat                 双击回滚
└── docs/
    ├── FAQ.md                   常见问题
    └── 实测记录.md              每条结论的验证过程
```

---

## 已知限制

- **通知栏广告挡不住**。`POST_NOTIFICATION` 被系统 `SYSTEM_FIXED` 锁死，`appops set` 读回仍是 `allow`，`pm revoke` 无效。`cmd notification` 也没有关闭渠道的子命令。所以商店自己发的下载进度通知会在。
- **`nemud.player_engine` 是厂商私有 prop**，版本升级后可能失效。失效也只是搜索栏回来，不会坏事。
- **桌面数据库路径写死了 Lawnchair**（`app.lawnchair`）。换第三方桌面的用户，第 4 步会跳过（脚本会提示）。
- **渠道包可能不同**。包名默认 `com.mumu.store`，改 `mumu-ad-clean.sh` 顶部 `PKG=` 一行即可。
- **`com.mumu.acc` 只在 MuMu 上验证过**。它是 ROM 内置的 UU 加速器；如果你的 MuMu 版本里没有这个包，脚本那几步会静默失败，不影响其他部分。
- **只测了 Android 15 + KernelSU**。Magisk 理论上一样，没跑过。

---

## 免责

改的是自己机器上的模拟器，动的是本地配置和组件状态，不涉及服务端。

所有改动都留了备份（`windows/backup/`）和 `revert` 路径。真出问题，两个 bat 双击就能还原。

MuMu 模拟器版权归网易所有，本项目只提供配置层面的自动化脚本，不包含任何 MuMu 的文件。
