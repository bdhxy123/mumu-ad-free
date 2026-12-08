# 常见问题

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
