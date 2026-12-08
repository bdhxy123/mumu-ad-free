# 常见问题

## 开机还是会弹广告，是不是没生效？

先分清是哪种广告，两个来源完全不同：

| 现象 | 来源 | 处理 |
|---|---|---|
| 桌面突然多出广告块 / 卡片 | `com.mumu.store` 的 4 个 AppWidgetProvider | `pm disable`（脚本已做） |
| 屏幕中间弹出窗口 / 右下角浮层 | **`com.mumu.acc`（UU 加速器）** | 见下 |
| 宿主机 MuMu 窗口右下角弹窗 | 宿主 `programAds.json` | `windows/去广告.bat` |

第二种是独立的包，**禁商店对它没有任何影响**。它是 ROM 预装的 priv-app，`SYSTEM_ALERT_WINDOW` 被系统预授予为 `granted=true`，开机收到 `com.mumu.action.LAUNCH_ACC_SERVICE_SILENTLY` 就起 `AccService` 弹窗，日志里会写：

```
Background started FGS: Allowed [callingPackage: com.mumu.acc; ...
  intent: Intent { cmp=com.mumu.acc/.AccService }; code:SYSTEM_ALERT_WINDOW_PERMISSION]
```

脚本 4.5 步专门处理它：`SYSTEM_ALERT_WINDOW` 设 ignore + 禁 `AccMsgReceiver` + 后台运行 ignore。验证：

```bash
adb shell appops get com.mumu.acc SYSTEM_ALERT_WINDOW
# 期望：SYSTEM_ALERT_WINDOW: ignore; rejectTime=+Xm ago
# rejectTime 有值 = 系统真的拒过一次，权限位生效了

adb shell dumpsys package com.mumu.acc | grep -A3 disabledComponents
# 期望：com.mumu.acc.AccMsgReceiver
```

---

## 重启后游戏中心图标先出现、几秒后又消失？

这是 v1 的 bug，已在 v2 修掉。原因：清理 SQL 用了 `intent LIKE '%component=com.mumu.store%.MainActivity%'`，而游戏中心自己的桌面图标就是这个 intent，于是每次开机自愈都把图标删掉。

v2 改成只删 widget 行：

```sql
DELETE FROM favorites WHERE itemType=4 AND appWidgetProvider LIKE 'com.mumu.store/%';
```

apply 日志现在会打 `ad widgets removed: N, app icons kept`，N 是删掉的广告块数。

如果图标已经丢了，手动插回去：

```bash
adb shell su -c "sqlite3 /data/data/app.lawnchair/databases/launcher_4_7_6_1.db \
  \"INSERT INTO favorites (title,intent,container,screen,cellX,cellY,spanX,spanY,itemType,rank,modified) \
  VALUES ('游戏中心','#Intent;action=android.intent.action.MAIN;category=android.intent.category.LAUNCHER;launchFlags=0x10200000;component=com.mumu.store/.MainActivity;end',-100,0,4,1,1,1,0,0,0);\""
adb shell am force-stop app.lawnchair && adb shell input keyevent HOME
```

---

## 日志里每行都出现两次？

本机的 `service.d` 会把开机脚本跑两遍（实测，原因未定位，但不是脚本副本、不是回读重复——`od -c` 看原始字节确实写了两份）。

v2 用 `mkdir` 原子锁挡掉了第二个实例，现在日志里会看到一行 `another instance is running (lock held), skip`，其余步骤只执行一次。

`apply` 本身幂等，所以就算没有锁也不会把系统搞坏，只是白 force-stop 桌面两次。

---

## 游戏中心还能用吗？

能。打开、搜索、下载、安装全部正常。

本工具禁的是四个 **AppWidgetProvider**（往桌面塞广告块的组件）和一个 **BroadcastReceiver**（让广告块复活的），加上摘掉悬浮窗权限。这些和商店的核心功能无关。

实测屏蔽悬浮窗后启动商店：

```
Status: ok / LaunchState: COLD / TotalTime: 507
mCurrentFocus=Window{... com.mumu.store/com.mumu.store.MainActivity}
```

---

## 为什么别人说要禁 `com.mumu.store`，你这里保留？

禁掉最干净，但代价是装不了新应用——模拟器自带的应用很少，没商店基本等于没软件用。

这是取舍问题，不是对错问题。想要彻底干净，把 `mumu-ad-clean.sh` 里加一行：

```bash
pm disable com.mumu.store
```

但这行一旦执行，恢复得用 `pm enable com.mumu.store`，或者在设置里还原。

---

## 桌面上的广告块删了又回来

说明 `WidgetOperateReceiver` 还活着。检查：

```bash
adb shell su -c "sh /data/local/tmp/mumu-ad-clean.sh status"
```

看 `WidgetOperateReceiver` 那行是不是 `[disabled]`。如果还是 `[enabled]`，说明 `pm disable` 没成功——通常是 root 没拿到。

---

## 我拦了 `mumu-apk.fp.ps.netease.com`，游戏中心下载不了东西

这就是本项目**不拦 CDN** 的原因。

那个域名同时提供广告图、应用图标、APK 安装包。实测一个 APK：

```
http=200  size=385617905  content-type=application/vnd.android.package-archive
```

你要是之前手贱加过 hosts，删掉这行：

```
0.0.0.0 mumu-apk.fp.ps.netease.com
```

Windows 的在 `C:\Windows\System32\drivers\etc\hosts`，模拟器内的在 `/system/etc/hosts`。

本工具的 `-Uninstall` 会自动清理。

---

## 通知栏还有广告

挡不住，认了。

- `POST_NOTIFICATION` 权限被 `SYSTEM_FIXED` 锁死，`pm revoke` 无效
- `appops set com.mumu.store POST_NOTIFICATION ignore` 读回仍是 `allow`
- `cmd notification` 没有关闭渠道的子命令

目前只有手动去系统设置里关：

```
设置 → 应用 → 游戏中心 → 通知 → 全部关闭
```

---

## 开屏广告每隔几天又回来了

检查 `startupImage/imageManager.json` 是不是只读：

```powershell
Get-Item "$env:APPDATA\Netease\MuMuPlayer\data\startupImage\imageManager.json" | Select-Object IsReadOnly
```

`True` 才对。如果变回 `False`，说明 MuMu 更新时重置了，重跑一次 `去广告.bat`。

---

## 右下角弹窗又出现了

同理，检查 `ProgramAds/programAds.json` 的只读状态。

另外看 hosts 里还有没有这两条：

```
0.0.0.0 shence-api.mumu.163.com
0.0.0.0 adl.netease.com
```

---

## 会不会影响模拟器性能

不会。禁组件、改 appops 都是一次性状态变更，不常驻任何进程，不注入、不 hook、不改帧率。

---

## 更新 MuMu 之后要重做吗

大概率要。

MuMu 升级会：
- 重置 `startupImage` 和 `ProgramAds` 目录
- 新增/重命名广告组件（包名后缀可能变）
- 覆盖 `/system/etc/hosts`

建议升完级重跑一遍两个脚本，然后 `status` 看一眼。

---

## 我能只清桌面广告，不动开屏吗

可以。别跑 `去广告.bat`，直接跑 Android 侧：

```bash
adb shell su -c "sh /data/local/tmp/mumu-ad-clean.sh apply"
```

---

## 这些改动安全吗

改的都是本地配置文件和组件启用状态，不联网、不上传、不改系统镜像。

每一项都有对应还原路径：
- 文件 → `windows/backup/` 里有时间戳备份
- 组件 → `pm enable`
- appops → `appops set ... default`
- hosts → `-Uninstall` 自动删

最坏情况：模拟器恢复出厂（设置 → 其他 → 恢复出厂）。
