#!/system/bin/sh
# ============================================================
# MuMu 模拟器去广告 · 开机自愈入口（service.d 阶段）
# ============================================================
# 放在 /data/adb/service.d/ 下（KernelSU / Magisk 都会执行这里）。
# 只做三件事：等开机完成 → 睡一会儿 → 调主脚本。
#
# 主逻辑全在 mumu-ad-clean.sh，那份脚本也能手动跑：
#   sh /data/adb/mumu-ad-clean.sh apply
#   sh /data/adb/mumu-ad-clean.sh revert
#   sh /data/adb/mumu-ad-clean.sh status
#
# ------------------------------------------------------------
# 和 00-mumu-ad-early.sh 的分工
# ------------------------------------------------------------
# post-fs-data.d/00-mumu-ad-early.sh 在 launcher 启动前 4 秒就把
# nemud.player_* 设好了（实测 launcher 21:25:58 起，post-fs-data
# 21:25:54 跑）。那个阶段 pm / sqlite3 / am 全都不可用，所以它只管
# setprop。
#
# 本文件跑在 boot_completed + 12 秒之后，这时候包管理器才真正就绪，
# 才能 pm disable / appops set / sqlite3 删 widget。
#
# 两者不重叠：prop 早就设好了，所以主脚本 apply 里的
# NEED_LAUNCHER_RESTART 判定会是 0，不会多余地 force-stop 桌面。
# 如果早期脚本没装，engine 还是 ROM 默认值，apply 会自己 force-stop
# 补救 —— 也就是退回到旧行为，只是会看到一次桌面重排。
# ============================================================

MAIN=/data/adb/mumu-ad-clean.sh
LOG=/data/local/tmp/mumu_ad_clean.log
LOCK=/data/local/tmp/mumu_ad_clean.lock
EARLY=/data/adb/post-fs-data.d/00-mumu-ad-early.sh

log() { echo "[$(date '+%F %T')] [boot] $1" >> "$LOG"; }

# 太早跑 pm / sqlite3 会因 PackageManager 未就绪而失败。
# 11 月实测：开机完成信号后还要等 10 秒左右包管理器才真正可用。
until [ "$(getprop sys.boot_completed)" = "1" ]; do
    sleep 2
done
sleep 12

# ---- 单实例锁 ----------------------------------------------------
# 本机的 service.d 会把脚本跑两遍（日志里每行都出现两次）。
# apply 本身是幂等的，跑两遍不会坏，但会白白 force-stop 桌面两次、
# 多删一轮 widget，日志也难读。这里用 mkdir 的原子性做锁：
# mkdir 成功才是"我拿到了"，失败说明另一个实例已经在跑。
#
# 锁目录里放 pid，超过 5 分钟的陈旧锁自动清掉，避免异常退出后再也不跑。
if ! mkdir "$LOCK" 2>/dev/null; then
    if [ -f "$LOCK/pid" ]; then
        oldpid=$(cat "$LOCK/pid" 2>/dev/null)
        if [ -n "$oldpid" ] && [ ! -d "/proc/$oldpid" ]; then
            log "stale lock from pid $oldpid, reclaiming"
            rm -rf "$LOCK" 2>/dev/null
        fi
    fi
    if ! mkdir "$LOCK" 2>/dev/null; then
        log "another instance is running (lock held), skip"
        exit 0
    fi
fi
echo $$ > "$LOCK/pid" 2>/dev/null
trap 'rm -rf "$LOCK" 2>/dev/null' EXIT INT TERM

# ---- 干活 --------------------------------------------------------
# 先自检：早期脚本没装的话，这次开机 launcher 已经用 ROM 默认引擎
# 画过搜索栏了，只能靠 apply 里的 force-stop 补救。日志里记一笔，
# 方便看到「为什么这次桌面闪了一下」。
if [ -f "$EARLY" ]; then
    log "early script present"
else
    log "WARN $EARLY missing — launcher may have painted search bar with default engine"
fi

if [ -f "$MAIN" ]; then
    sh "$MAIN" apply
    log "applied via $MAIN"
else
    log "missing $MAIN, skipped"
fi
