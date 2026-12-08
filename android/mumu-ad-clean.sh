#!/system/bin/sh
# ============================================================
# MuMu 模拟器去广告 · 模拟器内部脚本（Android 15 实测）
# ============================================================
# 用法：
#   sh mumu-ad-clean.sh apply    应用（开机自愈脚本也调这个）
#   sh mumu-ad-clean.sh revert   回滚
#   sh mumu-ad-clean.sh status   查看当前状态
#
# 需要 root。
#   MuMu：设置里开「Root 权限」，之后 adb shell 直接是 root，不要套 su
#   KernelSU / Magisk：adb shell su -c "sh ..."
#
# 设计原则：保留游戏中心，只去掉它弹广告的能力。
#   ✔ 游戏中心能打开 / 搜索 / 下载 / 安装
#   ✘ 不能往桌面塞广告块、不能弹悬浮窗广告
# ============================================================

LOG=/data/local/tmp/mumu_ad_clean.log

log() { echo "[$(date '+%F %T')] $1" >> "$LOG"; }

# 商店包名。改成别的渠道包时只动这一行。
PKG=com.mumu.store

# 四个桌面广告块（AppWidgetProvider）
WIDGETS="
$PKG/.widget.appWidgetProvider.AdBannerWidgetProvider
$PKG/.widget.appWidgetProvider.DailyDiscoveryWidgetProvider
$PKG/.widget.appWidgetProvider.HotActivityWidgetProvider
$PKG/.widget.appWidgetProvider.FlashSaleWidgetProvider
"

# 让广告块自己复活的广播接收器。不禁它，广告第二天会重新长出来。
RECEIVER=$PKG/.widget.receiver.WidgetOperateReceiver

# 桌面「无限大」大图弹窗 + 顶部搜索栏轮播条的真实来源。
#
# 2026-12-08 实测确认（4/4 复现）：这两块广告是 Lawnchair（app.lawnchair，
# /system/priv-app/Lawnchair/ 里的 MuMu 魔改版 15.0.0.7）**自己画的**，
# 既不是商店 widget，也不是 com.mumu.acc 的悬浮窗：
#
#   app.lawnchair:id/pic       [200,118][1400,818]   ← 「无限大」整块大图
#   app.lawnchair:id/memberText text="去广告"          ← 右上角角标
#   app.lawnchair:id/close     [1361,118][1397,154]  ← 关闭按钮
#   app.lawnchair:id/searchAdListView                  ← 顶部搜索栏轮播
#
# 代码里对应的模块名（classes5.dex 字符串实测命中）：
#   launcher_launching_campaign   顶部轮播条
#   launcher_popup                桌面大图弹窗
#   判定日志 '[ADRemovalShowManager] showOnStartAd allowed by ad removal setting'
#
# 两个 prop 都能压住它，机制不同：
#   nemud.player_engine=WOAPRO      → 启动弹窗 + 搜索栏广告 + 整个 mumu_search_bar 全没了
#   nemud.player_fchannel=yx1999    → 只压住启动弹窗，搜索栏还在
#
# 本脚本两个一起设，互为备份。这两个值是 MuMu 自家的「WOA / 合作渠道」标记，
# 不是破解值——厂商服务端本来就会给这些渠道下发免广告配置。
#
# ⚠ 两个 prop 都不是 persist.* 前缀（getprop 里没有持久化属性），重启后
#    回到 ROM 默认值 —— 出厂 engine=MUMU15 / fchannel=nochannel-mumu12。
#    实际存储是 Android 标准的 /dev/__properties__/，不是某个 /dev/props 文件
#    （曾经写成 /dev/props，那是不存在的路径）。值由 /system/bin/nemuhotd
#    和 ROM 里的 Lawnchair / SystemUI 在启动时设置。
#    所以每次开机都必须重设 —— 由 post-fs-data.d 的 00-mumu-ad-early.sh
#    （launcher 启动前）和 service.d 的本脚本（launcher 之后，兜底）共同保证。
#
# 另有一个干扰项必须知道：prefs 里的 mumu_startup_ad_record 记录了
# {"ad_id":...,"ad_show_times":1}。它是「这个广告已经弹过几次」的账本，
# 不清它的话弹窗只弹一次，会让人误以为某个改动生效了。测试时务必先删。
AD_ENGINE_PROP=nemud.player_engine
AD_ENGINE_VALUE=WOAPRO
AD_FCHANNEL_PROP=nemud.player_fchannel
AD_FCHANNEL_VALUE=yx1999

# revert 时 fchannel 要还原成什么。ROM 出厂值是 nochannel-mumu12，
# 但渠道包可能不同，所以 apply 第一次跑的时候会把原值记到这里。
ORIG_FCHANNEL_STASH=/data/local/tmp/mumu_orig_fchannel

# 开机弹窗的真正元凶：网易 UU 加速器，作系统 priv-app 预装在
# /system/priv-app/com.mumu.acc/。它带一条系统预授予的
# SYSTEM_ALERT_WINDOW（granted=true），开机收到
# com.mumu.action.LAUNCH_ACC_SERVICE_SILENTLY 就起 AccService 弹悬浮窗。
# 它和游戏中心是两个独立包，禁商店对它没有任何影响——这就是
# 「禁了商店怎么重启还弹广告」的原因。
ACC_PKG=com.mumu.acc

# 拉起 AccService 的静默广播接收器（开机自启就靠它们）。
# 只禁 Receiver，不动 AccService 本身——游戏中心里手动开加速还能用。
ACC_RECEIVERS="
$ACC_PKG/.AccMsgReceiver
"

# ------------------------------------------------------------
# root 检查
# ------------------------------------------------------------
# 走 /data/adb/service.d/ 时天然是 root；
# 手动 adb 跑的时候经常是 shell uid，pm/appops/sqlite3 全会被拒。
# 这里只警告不退出——apply 时组件那几步会失败，但日志会记下来。
require_root() {
    uid=$(id -u 2>/dev/null)
    if [ "$uid" != "0" ]; then
        echo "!! 当前不是 root（uid=$uid），pm / appops / sqlite3 会失败"
        echo "!! MuMu：设置里开「Root 权限」，adb shell 本身就是 root"
        echo "!! 真机/KernelSU/Magisk：用 su -c 包一层"
        log "WARN not root, uid=$uid"
        return 1
    fi
    return 0
}

# ------------------------------------------------------------
# 桌面数据库
# ------------------------------------------------------------
launcher_db() {
    # 先试常见固定位置（省一次全盘 find），找不到再扫。
    #
    # 用 launcher_*.db 而不是 launcher*.db：后者会优先命中 launcher.db
    # （字典序），而 sqlite3 打开一个不存在的库时会**自动创建一个 0 字节空库**，
    # 于是选中空库、SELECT 全返回空、日志显示 removed: 0，看起来像「没问题」。
    # 踩过一次，改用 launcher_*.db。
    for p in /data/data/app.lawnchair/databases /data/user/0/app.lawnchair/databases; do
        if [ -d "$p" ]; then
            f=$(ls "$p"/launcher_*.db 2>/dev/null | head -n 1)
            [ -n "$f" ] && echo "$f" && return
        fi
    done
    find /data -xdev -path "*/app.lawnchair/databases/launcher_*.db" 2>/dev/null | head -n 1
}

# ------------------------------------------------------------
do_apply() {
    log "=== apply start ==="
    require_root || log "continue as non-root, expect failures"

    # 记下改之前的 engine，用来判断桌面是否需要重建（见 1.4）
    _engine_before=$(getprop "$AD_ENGINE_PROP" 2>/dev/null)

    # 1. 干掉 MuMu 魔改 Lawnchair 自己画的启动广告
    #
    #    这是本项目最核心的一步，也是最后才找到的一步。
    #    前面禁 widget / 禁悬浮窗 / 删桌面残留全都管不到「无限大」大图，
    #    因为那块图是 app.lawnchair 自己 inflate 的 View
    #    （app.lawnchair:id/pic + memberText「去广告」+ close），
    #    不是 AppWidgetHost 里的 widget，也不是别的包的悬浮窗。
    #
    #    证据：
    #      uiautomator dump 里这些节点的 package=app.lawnchair
    #      dumpsys window 里只有 app.lawnchair 自己的两个窗口
    #      logcat 里 grep ADRemoval 零命中（日志被 release 包剥掉了）
    #
    #    两个 prop 的差别（单变量测试 4/4 复现）：
    #      engine=WOAPRO   → 弹窗消失 + searchAdListView 消失 + mumu_search_bar 整个消失
    #      fchannel=yx1999 → 弹窗消失，searchAdListView 还在
    #    两个都设，互为备份；降级时至少还能盖住弹窗。
    setprop "$AD_ENGINE_PROP" "$AD_ENGINE_VALUE" 2>/dev/null
    # 第一次 apply 时把 fchannel 原值存下来，revert 才知道还原成什么。
    # 已经是我们设的值时不要存 —— 否则多轮重启后会把 yx1999 当成原值。
    if [ ! -f "$ORIG_FCHANNEL_STASH" ]; then
        _cur_f=$(getprop "$AD_FCHANNEL_PROP" 2>/dev/null)
        if [ -n "$_cur_f" ] && [ "$_cur_f" != "$AD_FCHANNEL_VALUE" ]; then
            echo "$_cur_f" > "$ORIG_FCHANNEL_STASH" 2>/dev/null
        fi
    fi
    ORIG_FCHANNEL=$(cat "$ORIG_FCHANNEL_STASH" 2>/dev/null)
    [ -z "$ORIG_FCHANNEL" ] && ORIG_FCHANNEL=nochannel-mumu12
    setprop "$AD_FCHANNEL_PROP" "$AD_FCHANNEL_VALUE" 2>/dev/null
    log "$AD_ENGINE_PROP -> $(getprop $AD_ENGINE_PROP)"
    log "$AD_FCHANNEL_PROP -> $(getprop $AD_FCHANNEL_PROP)"

    # 1.4 判断桌面需不需要重建
    #     prop 是「桌面启动时读一次」的，改完必须让 launcher 重新起一遍才生效。
    #     但正常开机流程里，post-fs-data.d 的 00-mumu-ad-early.sh 已经在
    #     launcher 启动前把值设好了（实测早 4 秒），这时桌面第一次绘制
    #     就是无广告状态，再 force-stop 一次纯属多余 —— 还会让用户看到
    #     桌面闪一下、图标重排。
    #     只有两种情况需要重建：
    #       a) 手动跑 apply（桌面已在运行，读的是旧值）
    #       b) 早期脚本没装或被跳过（launcher 用了 ROM 默认引擎画完搜索栏）
    #     判断依据：本次 setprop 之前 engine 是否已经是目标值。
    if [ "$_engine_before" = "$AD_ENGINE_VALUE" ]; then
        NEED_LAUNCHER_RESTART=0
        log "engine already set before apply, launcher restart skipped"
    else
        NEED_LAUNCHER_RESTART=1
        log "engine was [$_engine_before], launcher restart needed"
    fi

    # 1.5 清掉广告投放账本
    #     mumu_startup_ad_record 记着 ad_show_times，不清它弹窗只弹一次，
    #     会让人把「已经弹过了」误判成「改动生效了」。
    PREFS=/data/data/app.lawnchair/shared_prefs/com.android.launcher3.prefs.xml
    if [ -f "$PREFS" ]; then
        sed -i '/mumu_startup_ad_record/d' "$PREFS" 2>/dev/null
        log "startup ad record cleared"
    fi

    # 2. 禁用桌面广告块
    for c in $WIDGETS; do
        pm disable "$c" >/dev/null 2>&1
        log "disable $(basename "$c") -> $?"
    done
    pm disable "$RECEIVER" >/dev/null 2>&1
    log "disable WidgetOperateReceiver -> $?"

    # 3. 摘掉悬浮窗能力（B 档核心）
    #    商店照样能用，但弹不出悬浮窗广告。
    #    实测这条重启模拟器后仍保留。
    appops set "$PKG" SYSTEM_ALERT_WINDOW ignore >/dev/null 2>&1
    log "appops SAW -> $(appops get "$PKG" SYSTEM_ALERT_WINDOW 2>/dev/null)"

    # 4. 掐掉后台常驻（可选，不影响前台使用）
    #    两个名字都设：Android 15 里 RUN_ANY_IN_BACKGROUND 是被系统读的那个，
    #    RUN_IN_BACKGROUND 留着是为了兼容旧版本和部分 ROM。
    appops set "$PKG" RUN_ANY_IN_BACKGROUND ignore >/dev/null 2>&1
    appops set "$PKG" RUN_IN_BACKGROUND ignore >/dev/null 2>&1
    log "appops RUN_ANY_IN_BACKGROUND -> ignore"

    # 4.5 关掉开机弹窗源：网易 UU 加速器（com.mumu.acc）
    #     它不在应用列表里，是 /system/priv-app 预装的，界面上根本找不到，
    #     所以只能从 appops 下手。三步：
    #       a) SAW 设 ignore —— 拿掉悬浮窗能力，弹不出来
    #       b) 静默启动的广播接收器禁用 —— 开机不再被拉起来
    #       c) 后台运行 ignore —— 起来了也活不久
    appops set "$ACC_PKG" SYSTEM_ALERT_WINDOW ignore >/dev/null 2>&1
    log "acc appops SAW -> $(appops get "$ACC_PKG" SYSTEM_ALERT_WINDOW 2>/dev/null)"
    appops set "$ACC_PKG" RUN_ANY_IN_BACKGROUND ignore >/dev/null 2>&1
    appops set "$ACC_PKG" RUN_IN_BACKGROUND ignore >/dev/null 2>&1
    for c in $ACC_RECEIVERS; do
        pm disable "$c" >/dev/null 2>&1
        log "disable acc $(basename "$c") -> $?"
    done

    # 5. 清桌面残留广告块
    #
    #    只删 widget 行（itemType=4），绝不删商店自己的启动图标。
    #    教训：写 intent LIKE '%component=$PKG%.MainActivity%' 会把
    #    「游戏中心」图标一起删掉——那个图标的 intent 正好就是
    #    #Intent;...component=com.mumu.store/.MainActivity;end。
    #    症状是开机后图标先出现、几秒后消失，用户以为商店被卸载了。
    #
    #    这一步必须 force-stop 才能安全写库（桌面开着会锁库），
    #    所以只在「确实还有广告 widget 要删」时才做，否则会白白
    #    重启一次桌面，把 1.4 的优化抵消掉。
    #
    #    这里重启过桌面之后就不再让第 6 步重启第二次：
    #    用 _launcher_rebuilt 标记，避免「force-stop 两次、HOME 两次」。
    DB=$(launcher_db)
    if [ -n "$DB" ]; then
        cp "$DB" "/data/local/tmp/launcher-backup-$(date +%Y%m%d-%H%M%S).db" 2>/dev/null
        # 删之前先数一遍，日志里留证
        before=$(sqlite3 "$DB" "SELECT COUNT(*) FROM favorites WHERE itemType=4 AND appWidgetProvider LIKE '$PKG/%';" 2>/dev/null)
        if [ "${before:-0}" != "0" ]; then
            am force-stop app.lawnchair
            sleep 1
            sqlite3 "$DB" "DELETE FROM favorites WHERE itemType=4 AND appWidgetProvider LIKE '$PKG/%';" 2>/dev/null
            log "cleaned $DB (ad widgets removed: ${before:-?}, app icons kept)"
            _launcher_rebuilt=1
        else
            log "no ad widgets in $DB, db untouched"
        fi
    else
        log "launcher db not found, skip"
    fi

    # 6. 重启桌面（只有前两步没重建过才需要）
    if [ "$NEED_LAUNCHER_RESTART" = "1" ] && [ -z "$_launcher_rebuilt" ]; then
        am force-stop app.lawnchair
        sleep 1
        input keyevent HOME
        log "launcher restarted"
    elif [ -n "$_launcher_rebuilt" ]; then
        # 上面已经 force-stop 过，桌面是停的，发一次 HOME 拉起来
        input keyevent HOME
        log "launcher restarted (after widget cleanup)"
    fi

    log "=== apply done ==="
}

# ------------------------------------------------------------
do_revert() {
    log "=== revert start ==="
    require_root || log "continue as non-root, expect failures"

    for c in $WIDGETS; do
        pm enable "$c" >/dev/null 2>&1
        log "enable $(basename "$c") -> $?"
    done
    pm enable "$RECEIVER" >/dev/null 2>&1
    log "enable WidgetOperateReceiver -> $?"

    appops set "$PKG" SYSTEM_ALERT_WINDOW default >/dev/null 2>&1
    appops set "$PKG" RUN_ANY_IN_BACKGROUND default >/dev/null 2>&1
    appops set "$PKG" RUN_IN_BACKGROUND default >/dev/null 2>&1
    log "appops reset to default"

    # UU 加速器恢复原状
    appops set "$ACC_PKG" SYSTEM_ALERT_WINDOW default >/dev/null 2>&1
    appops set "$ACC_PKG" RUN_ANY_IN_BACKGROUND default >/dev/null 2>&1
    appops set "$ACC_PKG" RUN_IN_BACKGROUND default >/dev/null 2>&1
    for c in $ACC_RECEIVERS; do
        pm enable "$c" >/dev/null 2>&1
        log "enable acc $(basename "$c") -> $?"
    done
    log "acc restored"

    # 搜索栏 prop 只能重启模拟器恢复
    ORIG_FCHANNEL=$(cat "$ORIG_FCHANNEL_STASH" 2>/dev/null)
    [ -z "$ORIG_FCHANNEL" ] && ORIG_FCHANNEL=nochannel-mumu12
    setprop "$AD_ENGINE_PROP" "" 2>/dev/null
    setprop "$AD_FCHANNEL_PROP" "$ORIG_FCHANNEL" 2>/dev/null
    log "$AD_ENGINE_PROP cleared, $AD_FCHANNEL_PROP -> $ORIG_FCHANNEL"

    # 把开机自愈的两个脚本挪走。
    #
    # 不挪的话 revert 是假的：post-fs-data.d 的早期脚本下次开机会重新
    # setprop，service.d 的入口会重新 apply 一遍 —— 卸载完重启广告全回来。
    # 改扩展名而不是删除，方便用户想恢复时改回来。
    for f in /data/adb/post-fs-data.d/00-mumu-ad-early.sh \
             /data/adb/service.d/99-mumu-ad-clean.sh; do
        if [ -f "$f" ]; then
            mv "$f" "$f.disabled" 2>/dev/null && log "disabled $f"
        fi
    done
    # 早期脚本和主脚本共用的 fchannel 备份，revert 完就没用了
    rm -f "$ORIG_FCHANNEL_STASH" 2>/dev/null

    am force-stop app.lawnchair
    sleep 1
    input keyevent HOME

    log "=== revert done ==="
}

# ------------------------------------------------------------
do_status() {
    echo "--- 启动广告开关（Lawnchair 自绘弹窗 / 搜索栏轮播）---"
    e=$(getprop "$AD_ENGINE_PROP" 2>/dev/null)
    f=$(getprop "$AD_FCHANNEL_PROP" 2>/dev/null)
    echo "  $AD_ENGINE_PROP = ${e:-（空）}$([ "$e" = "$AD_ENGINE_VALUE" ] && echo '  ✓')"
    echo "  $AD_FCHANNEL_PROP = ${f:-（空）}$([ "$f" = "$AD_FCHANNEL_VALUE" ] && echo '  ✓')"

    echo "--- 组件状态 ---"
    for c in $WIDGETS $RECEIVER; do
        short=$(basename "$c")
        if dumpsys package "$PKG" 2>/dev/null | grep -A20 disabledComponents | grep -q "$short"; then
            echo "  [disabled] $short"
        else
            echo "  [enabled ] $short"
        fi
    done

    echo "--- 权限状态 ---"
    # appops get 的输出本身就是 "OP_NAME: mode"，别再加前缀
    for op in SYSTEM_ALERT_WINDOW RUN_IN_BACKGROUND; do
        v=$(appops get "$PKG" "$op" 2>/dev/null | tr -d '\r' | head -n 1)
        [ -z "$v" ] && v="$op: (unset)"
        echo "  $v"
    done

    echo "--- UU 加速器（开机弹窗源）---"
    v=$(appops get "$ACC_PKG" SYSTEM_ALERT_WINDOW 2>/dev/null | tr -d '\r' | head -n 1)
    [ -z "$v" ] && v="SYSTEM_ALERT_WINDOW: (unset)"
    echo "  $v"
    for c in $ACC_RECEIVERS; do
        short=$(basename "$c")
        if dumpsys package "$ACC_PKG" 2>/dev/null | grep -A20 disabledComponents | grep -q "$short"; then
            echo "  [disabled] $short"
        else
            echo "  [enabled ] $short"
        fi
    done

    echo "--- 桌面残留 ---"
    DB=$(launcher_db)
    if [ -n "$DB" ]; then
        n=$(sqlite3 "$DB" "SELECT COUNT(*) FROM favorites WHERE appWidgetProvider LIKE '$PKG/%';" 2>/dev/null)
        echo "  $DB 剩 $n 条广告块"
    else
        echo "  未找到桌面数据库"
    fi

    echo "--- 游戏中心 ---"
    if pidof "$PKG" >/dev/null 2>&1; then
        echo "  运行中 (pid $(pidof "$PKG"))"
    else
        echo "  未运行（点开图标会自动起）"
    fi
}

# ------------------------------------------------------------
case "$1" in
    apply)  do_apply ;;
    revert) do_revert ;;
    status) do_status ;;
    *)
        echo "用法: sh $0 {apply|revert|status}"
        exit 1
        ;;
esac
