#!/system/bin/sh
# ============================================================
# MuMu 模拟器去广告 · 模拟器内部脚本（Android 15 实测）
# ============================================================
# 用法：
#   sh mumu-ad-clean.sh apply    应用（开机自愈脚本也调这个）
#   sh mumu-ad-clean.sh revert   回滚
#   sh mumu-ad-clean.sh status   查看当前状态
#
# 需要 root（KernelSU / Magisk）。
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
        echo "!! 先跑一次 adb root，或用 su -c 包一层"
        log "WARN not root, uid=$uid"
        return 1
    fi
    return 0
}

# ------------------------------------------------------------
# 桌面数据库
# ------------------------------------------------------------
launcher_db() {
    # 先试常见固定位置（省一次全盘 find），找不到再扫
    for p in /data/data/app.lawnchair/databases /data/user/0/app.lawnchair/databases; do
        if [ -d "$p" ]; then
            f=$(ls "$p"/launcher*.db 2>/dev/null | head -n 1)
            [ -n "$f" ] && echo "$f" && return
        fi
    done
    find /data -xdev -path "*/app.lawnchair/databases/launcher*.db" 2>/dev/null | head -n 1
}

# ------------------------------------------------------------
do_apply() {
    log "=== apply start ==="
    require_root || log "continue as non-root, expect failures"

    # 1. 隐藏顶部搜索栏 / 推荐条。
    #    厂商私有 prop，版本升级后可能失效，失效也无副作用。
    setprop nemud.player_engine WOAPRO
    log "player_engine -> $(getprop nemud.player_engine)"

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
    DB=$(launcher_db)
    if [ -n "$DB" ]; then
        cp "$DB" "/data/local/tmp/launcher-backup-$(date +%Y%m%d-%H%M%S).db" 2>/dev/null
        # 删之前先数一遍，日志里留证
        before=$(sqlite3 "$DB" "SELECT COUNT(*) FROM favorites WHERE itemType=4 AND appWidgetProvider LIKE '$PKG/%';" 2>/dev/null)
        am force-stop app.lawnchair
        sleep 1
        sqlite3 "$DB" "DELETE FROM favorites WHERE itemType=4 AND appWidgetProvider LIKE '$PKG/%';" 2>/dev/null
        log "cleaned $DB (ad widgets removed: ${before:-?}, app icons kept)"
    else
        log "launcher db not found, skip"
    fi

    # 6. 重启桌面
    am force-stop app.lawnchair
    sleep 1
    input keyevent HOME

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
    setprop nemud.player_engine "" 2>/dev/null
    log "player_engine cleared"

    am force-stop app.lawnchair
    sleep 1
    input keyevent HOME

    log "=== revert done ==="
}

# ------------------------------------------------------------
do_status() {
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
