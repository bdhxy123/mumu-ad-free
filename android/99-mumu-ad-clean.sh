#!/system/bin/sh
# ============================================================
# MuMu 模拟器去广告 · 开机自愈入口
# ============================================================
# 放在 /data/adb/service.d/ 下（KernelSU / Magisk 都会执行这里）。
# 只做三件事：等开机完成 → 睡一会儿 → 调主脚本。
#
# 主逻辑全在 mumu-ad-clean.sh，那份脚本也能手动跑：
#   sh /data/adb/mumu-ad-clean.sh apply
#   sh /data/adb/mumu-ad-clean.sh revert
#   sh /data/adb/mumu-ad-clean.sh status
# ============================================================

MAIN=/data/adb/mumu-ad-clean.sh
LOG=/data/local/tmp/mumu_ad_clean.log
LOCK=/data/local/tmp/mumu_ad_clean.lock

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
if [ -f "$MAIN" ]; then
    sh "$MAIN" apply
    log "applied via $MAIN"
else
    log "missing $MAIN, skipped"
fi
