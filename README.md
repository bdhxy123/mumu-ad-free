# mumu-ad-free · MuMu 模拟器去广告

把 MuMu 模拟器里的广告清干净，**但保留游戏中心**——因为很多人还得靠它装软件。

> 实测环境：MuMu Player 6.8.11.0 / Android 15 (SDK 35) / KernelSU root
> 全部结论都跑过一遍，删掉的部分能一键还原。

## 这是什么

一个人自己用模拟器，嫌广告烦，花时间把它弄掉，然后**把过程写下来放这儿**。

不收费，不带货，没广告位，不接受打赏，没有推广链接，也没打算靠它挣一分钱。
写出来只是因为「我踩过的坑，别人可以少踩一遍」。

> ### ⚠ 非官方，与网易无关
>
> 这是个人自用笔记，**不是网易 / MuMu 官方项目，没获得任何授权，也未与官方有过任何接触**。
> 作者不是 MuMu 用户（连账号都没注册过），跟网易没有雇佣、合作、代理或分成关系。
>
> 「MuMu」是网易的商标，这里只用于说明本项目作用于哪个软件，不表示任何官方背书。
> 仓库里不含 MuMu 的任何文件、安装包、图片或二进制，只有自己写的脚本和实测记录。

> ### 不碰任何付费功能
>
> **本项目不提供、不模拟、不绕过任何 MuMu 付费功能。**
>
> 官方有 VIP 去广告，那是官方的生意；这里改的是本地 prop、组件开关和配置文件，
> 跟账号体系、支付流程、服务端校验**完全无关**，一行都没碰过。
> 作者没有账号、没有登录、没有充值，也不知道 VIP 具体卖什么。
>
> 如果你愿意付钱支持官方，去买官方 VIP 更省事，也不会随版本失效。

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
| ✅ 清掉 | **桌面「无限大」大图弹窗** | 同上 + `setprop nemud.player_fchannel yx1999` |
| ✅ 清掉 | **搜索栏轮播广告条** | 同上 |
| ✅ 清掉 | **开机横幅轮播广告**（每 30 秒换一条） | 同上，450 帧开机连拍零命中 |
| ✅ 清掉 | 悬浮窗广告能力 | `appops set SYSTEM_ALERT_WINDOW ignore` |
| ✅ 清掉 | **开机弹窗广告**（UU 加速器） | 关 `com.mumu.acc` 的悬浮窗 + 禁 `AccMsgReceiver` |
| ✅ 清掉 | 神策埋点 / 广告跳转 | hosts 拦截 2 个域名 |
| **❌ 保留** | **游戏中心（应用商店）** | 能打开、搜索、下载、安装 |
| **❌ 保留** | **应用下载通道** | 见下面「一个坑」 |

---

## 跟 MuMu 自己的「VIP 去广告」是什么关系

先说清楚：**MuMu 官方本来就有付费去广告功能，我这个跟它没有关系。**

官方那条线的证据（`classes5.dex` 里挖出来的）：

```
Lcom/mumu/core/service/model/AdRemovalSetting;
Lcom/mumu/core/service/model/AdRemovalSettingModule;
```

以及三个看着像一键开关的键：

```
vip_launcher_ad_remove_popup
vip_launcher_ad_remove_searchbar
vip_launcher_ad_remove_widgets
```

我试过往 `com.android.launcher3.prefs.xml` 里注入这三个 `<boolean value="true">`，push + 改属主 + `restorecon` + 重启 launcher：

**三项全无变化，广告一条没少。**

（反推）这三个键没有本地 `boolean` 读取路径被拉起，大概率只有服务端校验 VIP 之后那条分支才会读它们。也就是说 —— **它认的是账号状态，不是本地开关。**

顺带一提，那块「无限大」大图右上角的 `memberText="去广告"` 角标，就是「点这里去买 VIP」的入口。我把它去掉的方式是让整个弹窗不出现，不是去调那个角标。

### 所以这个项目的定位

| | 官方 VIP | 本项目 |
|---|---|---|
| 要账号 | 是 | **不要，全程没登录** |
| 要花钱 | 是 | 不要 |
| 手段 | 服务端校验 + 客户端读开关 | 改本地 prop / 禁组件 / 清配置文件 |
| 覆盖范围 | 官方承诺的那部分 | 我实测到的这些，见上表 |
| 换版本 | 官方跟着更 | **可能失效**，见「已知限制」 |
| 稳定性 | 官方保证 | 不保证，随时可能被改掉 |

作者本人**没有 MuMu 账号，也没登录过**，所有结论都来自本地抓包、反编译和截图对照。这不是绕过付费墙，是压根没走它那条路——两条路互不相干，官方那套该怎么用还怎么用。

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

> 补了第三个坑（「无限大」弹窗的真实来源），单独放在下面「坑 3」。那一个推翻了前两版结论。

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

### 坑 3：禁了商店、也禁了 UU 加速器，桌面正中还是杵着「无限大」

这是本项目挖得最深的一个坑，前后推翻了两次自己的判断。

第一版结论：这是商店的 widget。
第二版结论：这是 `com.mumu.acc` 的悬浮窗。

**两个都错。**

`uiautomator dump` 一跑就露馅——那块大图的 `package` 是 `app.lawnchair`：

```
package="app.lawnchair"  id=app.lawnchair:id/pic        bounds=[200,118][1400,818]
package="app.lawnchair"  id=app.lawnchair:id/member     bounds=[1266,118][1352,154]
  └ memberIcon  (ImageView)
  └ memberText  text="去广告"
package="app.lawnchair"  id=app.lawnchair:id/close      bounds=[1361,118][1397,154]
```

也就是说：**这块「无限大」大图 + 右上角「去广告」角标 + 关闭按钮，全是 Lawnchair 自己 inflate 出来的 View。**

`dumpsys window` 里也只有 `app.lawnchair` 自己的两个窗口，没有任何独立悬浮窗层：

```
Window #6 Window{fb74754 u0 app.lawnchair/app.lawnchair.LawnchairLauncher} appop=NONE
Window #7 Window{4f94e30 u0 app.lawnchair/app.lawnchair.LawnchairLauncher} appop=NONE
```

MuMu 把 `Lawnchair`（一个开源启动器）魔改成了 `15.0.0.7`，塞进 `/system/priv-app/Lawnchair/`，然后在里面加了自家广告模块。反编译 `classes5.dex` 能看到这些定制类：

```
Lcom/mumu/core/ad/StartupAdRecord;
Lcom/mumu/core/service/model/AdRemovalSetting;
Lcom/mumu/core/service/model/AdRemovalSettingModule;
Lcom/android/launcher3/databinding/MumuStartupAdBinding;
```

对应字符串里有两个模块名，正好对上两块广告：

```
launcher_launching_campaign   → 顶部搜索栏轮播条
launcher_popup                → 桌面「无限大」大图弹窗
```

判定逻辑的日志 tag 是 `[ADRemovalShowManager]`，关键那行：

```
[ADRemovalShowManager] showOnStartAd allowed by ad removal setting
```

它拿 `nemud.player_fchannel` 去比对服务端下发的 `mumu_ad_removal_config.exclude_fchannels` 列表。列表里那 18 个都是 MuMu 的合作渠道（`yx1999`、`yx-myqx`、`taptap-c-1999`……），**这些渠道本来就是免广告的**。默认的 `nochannel-mumu12` 不在表里，所以广告照常放。

于是解法就一行字：

```bash
setprop nemud.player_engine WOAPRO
setprop nemud.player_fchannel yx1999
```

**不是破解，是把机器伪装成合作渠道。** 厂商服务端本来就会给这些渠道下发免广告配置，我们只是让本地判定也认这个身份。

#### 单变量测试结果

改完 prop 一定要重启 launcher（`am force-stop app.lawnchair` + HOME）才生效。四个配置各跑一遍：

| engine | fchannel | 桌面大图弹窗 | 搜索栏轮播 | `mumu_search_bar` |
|---|---|---|---|---|
| 空 | `nochannel-mumu12` | **有** | 有 | 在 |
| 空 | `yx1999` | 无 | **有** | 在 |
| `WOAPRO` | `nochannel-mumu12` | 无 | 无 | **整个消失** |
| `WOAPRO` | `yx1999` | 无 | 无 | 整个消失 |

`A→C→A→C` 交替跑了 4 轮，结果稳定复现。所以：

- `fchannel=yx1999` 只压住弹出的大图
- `engine=WOAPRO` 连搜索栏广告和整个搜索栏一起干掉
- 两个都设最保险

（`WOAPRO` 就是 MuMu 的「Windows on ARM 专业版」标识，代码里紧挨着 `WOA`。engine 变了，launcher 走的是另一条布局分支，压根不去加载广告视图。）

#### 别用 18 秒下结论

上表最初是用 18 秒观察窗测的，**这个窗口会把结论测反**。

后来补测基线：清空 prop 后**30 秒就出第一条横幅**，并且每 30 秒换一条（无限大 → 燕云江湖 → 烈焰觉醒 → 大话西游 → 无限大 → 烈焰觉醒）。18 秒正好卡在「还没出」和「已经出」中间，看起来就像广告被去掉了。

所以判定一律 **拍满 180 秒**，30/60/90/120/150/180 各取一帧分别看，不要只拍最后一帧。

另外一个更硬的证据：把拍摄脚本挂进 `service.d`，重启后自动连拍 **450 帧、覆盖开机后约 480 秒**，按 md5 分组只有 9 组（桌面无动画），OCR 全部是 `游戏中心 / 火影忍者 / QQ / KernelSU / Scene4 / Framex` + 时钟，**整个开机全程零横幅**。

#### 附带踩的坑：广告有个「已投放」账本

`com.android.launcher3.prefs.xml` 里有这么一条：

```xml
<string name="mumu_startup_ad_record">
  {"ad_id":"4YOu5x-BCMhtJ","ad_last_time":1796368781550,"ad_show_times":1}
</string>
```

`ad_show_times` 是计数。**不清它，弹窗只弹一次**——第二次启动就没有了，会让人误以为「我那个改动生效了」。

这个坑把我坑了一轮：A 组（基线）连跑两次都显示无弹窗，差点得出「基线的广告本来就不出现」的错误结论。后来发现是账本在起作用，改成每次测试前先 `sed -i '/mumu_startup_ad_record/d'` 才拿到干净数据。

现在 `apply` 里会顺手清掉它，保证每次开机都能真实看到效果。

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

需要 root。

**MuMu 自带 root**：设置里打开「Root 权限」后，`adb shell` 直接就是 root，设备上没有 `su` 可执行文件，所以命令**不要套 `su -c`**：

```bash
adb shell id          # uid=0(root) ... context=u:r:su:s0  ← 已经是 root
adb push android/mumu-ad-clean.sh /data/local/tmp/
adb shell "sh /data/local/tmp/mumu-ad-clean.sh apply"
adb shell "sh /data/local/tmp/mumu-ad-clean.sh status"
adb shell "sh /data/local/tmp/mumu-ad-clean.sh revert"
```

如果你用的是真机 + KernelSU/Magisk，`adb shell` 不是 root，就要加：

```bash
adb shell su -c "sh /data/local/tmp/mumu-ad-clean.sh apply"
```

两种都能跑，脚本本身不关心调用方式。

### 开机自动跑

```bash
adb push android/mumu-ad-clean.sh /data/adb/
adb push android/00-mumu-ad-early.sh /data/adb/post-fs-data.d/
adb push android/99-mumu-ad-clean.sh /data/adb/service.d/
adb shell "chmod 755 /data/adb/mumu-ad-clean.sh /data/adb/post-fs-data.d/00-mumu-ad-early.sh /data/adb/service.d/99-mumu-ad-clean.sh"
```

两个入口分工，缺一个就会出现「开机先闪一下搜索栏」：

| 脚本 | 目录 | 什么时候跑 | 干什么 |
|---|---|---|---|
| `00-mumu-ad-early.sh` | `post-fs-data.d/` | launcher 启动**前**约 4 秒 | 只 `setprop` 两个 `nemud.player_*` |
| `99-mumu-ad-clean.sh` | `service.d/` | 开机完成 + 12 秒 | 禁组件、appops、删 widget（这阶段 `pm`/`sqlite3` 才可用） |

> 开机自愈这步是**必需的**，不是可选优化。`nemud.player_engine` / `nemud.player_fchannel` 都不是 `persist.*` 前缀，重启模拟器就回 ROM 出厂值（`engine=MUMU15` / `fchannel=nochannel-mumu12`），桌面大图弹窗会回来。
> 实际存储在 Android 标准的 `/dev/__properties__/`，不是某个 `/dev/props` 文件（早期文档写错过，那个路径不存在）。

**为什么必须两个脚本，只放 `service.d` 不行**（实测时序，MuMu 12 / Android 15）：

```
21:25:54.0    post-fs-data.d 跑（uptime≈3s）
21:25:58.975  launcher 进程启动 —— 此刻读 nemud.player_engine
21:26:01.270  Boot is finished
21:26:13.780  service.d 才设 prop（等 boot_completed + sleep 12）
```

`launcher` 比 `service.d` 早 **14 秒**。只装 `service.d` 的话，桌面已经按 ROM 默认引擎 `MUMU15` 把顶部搜索栏轮播画出来了，之后脚本设完 prop 再 `am force-stop` 重建一遍桌面。肉眼看到的就是**「重启后先弹一条搜索栏广告，等几十秒自己没了」**——很容易被误认为广告有超时机制，其实是脚本迟到后补救重建。

装了 `post-fs-data.d` 的早期脚本后，桌面第一次绘制就是无广告状态，`apply` 里的 `NEED_LAUNCHER_RESTART` 判定为 0，不再多余地 force-stop，桌面也不会闪一下重排。

**怎么确认三个文件都到位了**：

```bash
adb shell "ls -l /data/adb/mumu-ad-clean.sh /data/adb/post-fs-data.d/00-mumu-ad-early.sh /data/adb/service.d/99-mumu-ad-clean.sh"
```

日志有两份：

```bash
adb shell "cat /data/local/tmp/mumu_ad_early.log"   # 早期脚本：只记 prop 前后值
adb shell "cat /data/local/tmp/mumu_ad_clean.log"   # 主脚本：记每一步结果
```

早期日志正常长这样（`uptime` 必须小于 5，`boot_completed` 必须是空）：

```
[2026-12-08 21:25:54] [early] start uptime=3.05 boot_completed=[]
[2026-12-08 21:25:54] [early] before engine=[MUMU15] fchannel=[nochannel-mumu12]
[2026-12-08 21:25:54] [early] after engine=[WOAPRO] fchannel=[yx1999]
[2026-12-08 21:25:54] [early] done uptime=3.09
```

如果 `boot_completed` 已经有值 `1`，说明这个脚本被放到了 `service.d` 而没放 `post-fs-data.d`，早期执行的意义就没了。

> **本机的 `service.d` 会把脚本跑两遍**（实测日志每行出现两次）。`apply` 幂等，跑两遍不会坏。所以两个入口都用 `mkdir` 的原子性做了单实例锁，第二个实例直接退出。

---

## 交给 AI 帮你跑（给不会用命令行的人）

不打算自己敲命令的话，可以把仓库地址直接丢给 AI（Claude Code、Cursor、DSH 之类能开终端的都行），让它代劳。下面这段可以整段复制过去：

> 直接复制下面这个代码块里的全部内容，粘贴给 AI。第一行是仓库地址，AI 会自己点开 README 照着做。填一下你的 MuMu 版本更好，不填也行。

```
帮我装这个：https://github.com/bdhxy123/mumu-ad-free

我的环境：MuMu 模拟器，版本 ___，安卓版本 ___（不确定就自己查）

请按下面的顺序来，每一步做完先告诉我结果，别一口气跑完：
1. 先只跑 status，让我看当前状态，什么都别改
2. 确认 adb 能连上模拟器（adb devices 要有设备）
3. 确认 adb shell id 是 uid=0(root)。如果只是 uid=2000(shell)，
   先去 MuMu 设置里打开「Root 权限」，再重启模拟器，然后重来第 3 步
4. 跑 apply，把完整输出贴给我
5. 按 README 里「开机自动跑」那一节部署三个文件，两个目录都要：
   /data/adb/mumu-ad-clean.sh
   /data/adb/post-fs-data.d/00-mumu-ad-early.sh
   /data/adb/service.d/99-mumu-ad-clean.sh
   并确认 ls -l 三个都在
6. 重启模拟器，等 3 分钟，然后截图桌面顶部给我看
7. 贴 /data/local/tmp/mumu_ad_early.log 给我，
   我要看 boot_completed 是不是空的（空的才对）
```

**这套东西对 AI 的难度，实话实说：**

| 环节 | AI 能不能自己搞定 |
|---|---|
| 找 MuMu 安装目录、连 adb | 能 |
| 跑 apply / revert | 能 |
| **在 MuMu 设置里打开 Root 开关** | **不能**，图形界面得你自己点 |
| 判断「到底有没有广告」 | **容易翻车**，见下 |

最后一条是重点。**"没看到广告"和"没有广告"是两回事**：
广告要开机后 30 秒才出，之后每 30 秒换一条。任何在 20 秒内下的结论都是假的。
所以要么让 AI 拍满 3 分钟取多帧，要么自己肉眼盯着看够 3 分钟。
我在 `docs/实测记录.md` 里专门写了一节讲这个坑，可以叫 AI 先读那一节再动手。

还有一个相邻的坑：**"等了三十秒广告自己没了"也不等于成功**。如果只装了 `service.d` 没装 `post-fs-data.d`，那个"自己没了"是脚本迟到后 `force-stop` 重建桌面造成的（详见「开机自动跑」）。真正的成功标准是**桌面顶部从一开始就没有搜索栏**，不是"等一会儿会消失"。判断方法看 `mumu_ad_early.log` 里的 `boot_completed` 是不是空。

**别人装完一定能得到和我一样的效果吗**——不一定，取决于三件事：

1. **MuMu 版本**。我只在 `6.8.11.0 / Android 15 (SDK 35)` 上验证过。`WOAPRO`、`yx1999` 是厂商内部值，换版本可能改。
2. **root 方案**。我用的是 MuMu 自带 root。脚本依赖 `post-fs-data.d` + `service.d` 开机自愈，这需要真 root（Magisk / KernelSU，或 MuMu 自带 root 的等价机制）。**发现目录里放了脚本却没被执行过，说明这条链路不通**——判断方法是看两份日志里有没有 `[early] start` 和 `[boot] applied via`。
3. **有没有别的渠道包**。包名默认 `com.mumu.store`，渠道包不同要改脚本顶部 `PKG=`。

装完先跑 `status`，输出里 `player_engine` 和 `player_fchannel` 不是 `WOAPRO` / `yx1999`，就说明没成功，别急着下结论。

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
│   ├── 00-mumu-ad-early.sh      开机最早阶段只 setprop，放 /data/adb/post-fs-data.d/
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
- **两个 `nemud.player_*` prop 都不持久**。它们不是 `persist.*` 前缀，重启模拟器回到 ROM 出厂值（`engine=MUMU15` / `fchannel=nochannel-mumu12`）。靠 `post-fs-data.d` + `service.d` 两个入口开机自动重设，卸掉脚本广告就回来。
- **`WOAPRO` / `yx1999` 是厂商内部值**，MuMu 换版本后可能改。改了就只剩「去掉 widget、去掉悬浮窗、去掉开屏图」这些，桌面大图弹窗会回来。
- **桌面数据库路径写死了 Lawnchair**（`app.lawnchair`）。换第三方桌面的用户，第 4 步会跳过（脚本会提示）。
- **渠道包可能不同**。包名默认 `com.mumu.store`，改 `mumu-ad-clean.sh` 顶部 `PKG=` 一行即可。
- **`com.mumu.acc` 只在 MuMu 上验证过**。它是 ROM 内置的 UU 加速器；如果你的 MuMu 版本里没有这个包，脚本那几步会静默失败，不影响其他部分。
- **只测了一个版本**：MuMu Player 6.8.11.0 / Android 15 (SDK 35) / MuMu 自带 root。KernelSU、Magisk 理论上一样（脚本只用 `pm`/`appops`/`setprop`/`sqlite3`），没跑过。

---

## 免责

改的是自己机器上的模拟器，动的是本地配置和组件状态，不涉及服务端，不联网，不上传任何东西。

**这个项目不赚钱，也不打算赚钱。** 没有付费版、没有赞助入口、没有联盟推广链接、没有广告位、没有引流到任何地方。仓库是 MIT 许可，随便看随便改，不需要给我任何东西。如果你愿意付钱支持官方，去买官方 VIP 更省事。

**备份是运行时自己生成的，仓库里不带。** `mumu-ads.ps1` 每次动手前会把 `imageManager.json`、`programAds.json`、桌面数据库复制到 `windows/backup/`（首次运行自动建目录，已被 `.gitignore` 排除）。所以 clone 下来这个目录是空的，跑过一次才会有东西。

还原走 `恢复.bat`，它从 `BackupDir` 里取最新一份往回放 —— 也就是说**必须先跑过一次「去广告」才有备份可还原**，没跑过就没有东西可恢复。

MuMu 模拟器版权归网易所有。本仓库只有自己写的脚本和文档（`.sh` / `.ps1` / `.bat` / `.md`），不含 MuMu 的任何文件、安装包或二进制，也不含 adb。

### 用之前请自己判断

- **只在自己电脑上、自己的模拟器上用。** 别拿去卖、别包成收费服务、别做成安装包分发。
- **会改坏东西。** 脚本动的是 `pm disable`、`appops`、`prefs.xml`、launcher 数据库。作者只在自己机器上跑过，出问题按 `revert` 回滚，**不承诺能救回来**。
- **不要指望它一直有效。** 那两个 prop 是厂商内部值，官方改一行代码就可能失效，届时需要重新分析。
- **本项目不是对官方付费功能的替代或破解。** 它走的是与官方 VIP 完全无关的本地配置路径（见上面「跟 MuMu 自己的 VIP 去广告是什么关系」）。作者没有 MuMu 账号，未登录，未绕过任何账号或支付校验。
- **作者不承担任何责任。** 使用即表示你自己承担风险和后果。
- **可能违反 MuMu 的用户协议。** 改客户端本地行为在很多软件的服务条款里是不被允许的，用之前请自己读一遍 MuMu 的协议，自行判断。
- **如果网易方面认为本项目有问题**，请通过仓库 Issue 联系，会配合下架。

本项目采用 MIT 许可（见 `LICENSE`），仅覆盖本仓库内自己写的代码与文档。
