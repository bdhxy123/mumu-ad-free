#!/system/bin/sh
# ============================================================
# MuMu 模拟器去广告 · 开机最早阶段设 prop
# ============================================================
# 放在 /data/adb/post-fs-data.d/ 下（KernelSU / Magisk 都会执行这里）。
#
# ------------------------------------------------------------
# 为什么 service.d 里的 99-mumu-ad-clean.sh 不够
# ------------------------------------------------------------
# launcher（app.lawnchair）在 sys.boot_completed 之前就起来了。
# 实测时间线（MuMu 12 / Android 15，2026-12-08）：
#
#   21:25:54.0   post-fs-data.d 阶段（uptime≈3s）
#   21:25:58.975 launcher 进程启动，此刻读 nemud.player_engine
#   21:26:01.270 Boot is finished
#   21:26:13.780 service.d 才设 prop（等 boot_completed + sleep 12）
#
# 中间这 14 秒里桌面已经按 ROM 默认引擎 MUMU15 把搜索栏轮播
# 画出来了；之后 service.d 设完 prop 再 force-stop 重建一次桌面。
# 肉眼看到的现象就是「开机先弹一条搜索栏广告，等几十秒自己没了」，
# 容易被误认为广告有超时机制。
#
# post-fs-data.d 在 launcher 启动前 4 秒就跑，在这里设好 prop，
# 桌面第一次绘制就已经是无广告状态，不需要靠 force-stop 补救。
#
# ------------------------------------------------------------
# 本文件只做 setprop
# ------------------------------------------------------------
# pm / sqlite3 / am 这个阶段都不可用（PackageManager 还没起来），
# 禁组件、删残留图标、改 host 全部交给 service.d 的
# 99-mumu-ad-clean.sh 接着干。两个文件分工不重叠。
# ============================================================

MAIN=/data/adb/mumu-ad-clean.sh
LOG=/data/local/tmp/mumu_ad_early.log
LOCK=/data/local/tmp/mumu_ad_early.lock
ORIG_FCHANNEL_STASH=/data/local/tmp/mumu_orig_fchannel

log() { echo "[$(/system/bin/date '+%F %T')] [early] $1" >> "$LOG" 2>/dev/null; }

# post-fs-data.d 会被跑两遍（跟 service.d 一样），用 mkdir 的原子性去重。
if ! mkdir "$LOCK" 2>/dev/null; then
    exit 0
fi
trap 'rm -rf "$LOCK" 2>/dev/null' EXIT INT TERM

# 常量以主脚本为准，读不到再退回内置默认值。
# 主脚本改动时这里会自动跟上，不用两处同步。
AD_ENGINE_PROP=$(/system/bin/sed -n 's/^AD_ENGINE_PROP=//p' "$MAIN" 2>/dev/null | /system/bin/head -1)
AD_ENGINE_VALUE=$(/system/bin/sed -n 's/^AD_ENGINE_VALUE=//p' "$MAIN" 2>/dev/null | /system/bin/head -1)
AD_FCHANNEL_PROP=$(/system/bin/sed -n 's/^AD_FCHANNEL_PROP=//p' "$MAIN" 2>/dev/null | /system/bin/head -1)
AD_FCHANNEL_VALUE=$(/system/bin/sed -n 's/^AD_FCHANNEL_VALUE=//p' "$MAIN" 2>/dev/null | /system/bin/head -1)

[ -z "$AD_ENGINE_PROP" ]    && AD_ENGINE_PROP=nemud.player_engine
[ -z "$AD_ENGINE_VALUE" ]   && AD_ENGINE_VALUE=WOAPRO
[ -z "$AD_FCHANNEL_PROP" ]  && AD_FCHANNEL_PROP=nemud.player_fchannel
[ -z "$AD_FCHANNEL_VALUE" ] && AD_FCHANNEL_VALUE=yx1999

OLD_E=$(getprop "$AD_ENGINE_PROP" 2>/dev/null)
OLD_F=$(getprop "$AD_FCHANNEL_PROP" 2>/dev/null)

log "start uptime=$(/system/bin/cut -d' ' -f1 /proc/uptime 2>/dev/null) boot_completed=[$(getprop sys.boot_completed)]"
log "before engine=[$OLD_E] fchannel=[$OLD_F]"

# 备份 fchannel 原值，供 revert 还原。只在还没备份、且当前值不是
# 我们设的值时写，避免重启多轮后把自己的值当成原值存下来。
if [ ! -f "$ORIG_FCHANNEL_STASH" ] && [ -n "$OLD_F" ] && [ "$OLD_F" != "$AD_FCHANNEL_VALUE" ]; then
    echo "$OLD_F" > "$ORIG_FCHANNEL_STASH" 2>/dev/null
    log "stashed orig fchannel=[$OLD_F]"
fi

setprop "$AD_ENGINE_PROP" "$AD_ENGINE_VALUE" 2>/dev/null
setprop "$AD_FCHANNEL_PROP" "$AD_FCHANNEL_VALUE" 2>/dev/null

log "after engine=[$(getprop "$AD_ENGINE_PROP")] fchannel=[$(getprop "$AD_FCHANNEL_PROP")]"
log "done uptime=$(/system/bin/cut -d' ' -f1 /proc/uptime 2>/dev/null)"
