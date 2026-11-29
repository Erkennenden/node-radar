# Linux, read-only. One shared interval for aggregate and logical CPU samples.
export LC_ALL=C
awk '
function snapshot(previous,   line, f, name, total, idle, i, dt, percent) {
    while ((getline line < "/proc/stat") > 0 && line ~ /^cpu[0-9]* /) {
        split(line, f)
        name = f[1]
        total = 0
        for (i = 2; i <= 9; i++) total += f[i]
        idle = f[5] + f[6]
        if (previous) {
            ticks[name] = total
            rest[name] = idle
        } else if (name in ticks && (dt = total - ticks[name]) > 0) {
            percent = 100 * (1 - (idle - rest[name]) / dt)
            percent = percent < 0 ? 0 : (percent > 100 ? 100 : percent)
            if (name == "cpu") printf "NR_CPU %.1f\n", percent
            else printf "NR_CORE %d %.1f\n", substr(name, 4), percent
        } else if (name != "cpu") {
            printf "NR_CORE %d NA\n", substr(name, 4)
        }
    }
    close("/proc/stat")
}
BEGIN { snapshot(1); system("sleep 1"); snapshot(0) }'

awk '$1=="MemTotal:" {mt=$2} $1=="MemAvailable:" {ma=$2}
     $1=="SwapTotal:" {st=$2} $1=="SwapFree:" {sf=$2}
     END {if (mt!="" && ma!="") print "NR_MEM", mt, ma;
          if (st!="" && sf!="") print "NR_SWAP", st, sf}' /proc/meminfo
awk '{print "NR_LOAD", $1, $2, $3}' /proc/loadavg
awk '{printf "NR_UP %.0f\n", int($1)}' /proc/uptime
# comm contains the executable name only. rss is in KiB; ps %cpu is the
# process lifetime average expressed as a percentage of one logical CPU.
ps -eo pid=,rss=,pcpu=,stat=,comm= --sort=-rss 2>/dev/null |
    head -n 5 | awk '{$1=$1; print "NR_PROC", $0}'

if command -v mthreads-gmi >/dev/null 2>&1; then
    printf '%s\n' 'NR_PROBE MUSA'
    timeout -k 1s 8s mthreads-gmi 2>/dev/null | sed '/^Processes:/,$d'
fi
if command -v nvidia-smi >/dev/null 2>&1; then
    printf '%s\n' 'NR_PROBE NVIDIA'
    fields=index,utilization.gpu,memory.used,memory.total
    detail=temperature.gpu,power.draw,clocks.current.sm,pci.bus_id,driver_version
    if gpu_rows=$(timeout -k 1s 8s nvidia-smi --query-gpu="$fields,$detail,name" --format=csv,noheader,nounits 2>/dev/null); then
        printf '%s\n' "$gpu_rows" | sed 's/^/NR_NV_DETAIL /'
    else
        status=$?
        # Older drivers may reject a field in the extended query.
        if [ "$status" != 124 ] && [ "$status" != 137 ] &&
            gpu_rows=$(timeout -k 1s 8s nvidia-smi --query-gpu="$fields,name" --format=csv,noheader,nounits 2>/dev/null); then
            printf '%s\n' "$gpu_rows" | sed 's/^/NR_NVIDIA /'
        fi
    fi
fi
if command -v npu-smi >/dev/null 2>&1; then
    printf '%s\n' 'NR_PROBE Ascend'
    if npu_rows=$(timeout -k 1s 8s npu-smi info 2>/dev/null); then
        printf '%s\n' "$npu_rows" | awk 'tolower($0) ~ /process[[:space:]]+(id|name|memory)/ {exit}
            /^[[:space:]]*\|/ {sub(/^[[:space:]]*/, ""); print "NR_ASC", $0}'
    fi
fi
printf '\n%s%s\n' NR_ SAMPLED
