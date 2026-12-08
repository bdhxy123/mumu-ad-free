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

log() { echo "[$(date '+%F %T')] [boot] $1" >> "$LOG"; }

# 太早跑 pm / sqlite3 会因 PackageManager 未就绪而失败。
# 11 月实测：开机完成信号后还要等 10 秒左右包管理器才真正可用。
until [ "$(getprop sys.boot_completed)" = "1" ]; do
    sleep 2
done
sleep 12

if [ -f "$MAIN" ]; then
    sh "$MAIN" apply
    log "applied via $MAIN"
else
    log "missing $MAIN, skipped"
fi
