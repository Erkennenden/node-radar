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
if nv_smi=$(PATH="$PATH:/usr/local/nvidia/bin:/usr/lib/wsl/lib" command -v nvidia-smi); then
    printf '%s\n' 'NR_PROBE NVIDIA'
    query_nvidia() {
        nv_status=0
        nv_output=$(timeout -k 1s 8s "$nv_smi" --query-gpu="$1" --format=csv,noheader,nounits 2>&1) || nv_status=$?
        # A failed batch can still contain usable devices. Only forward card rows
        # and structured diagnostics from the remote command.
        printf '%s\n' "$nv_output" | awk -v prefix="$2" -v status="$nv_status" '
            /^[[:space:]]*[0-9]+[[:space:]]*,/ { print prefix, $0; cards++; next }
            /^[[:space:]]*$/ || /^No devices were found[.]?[[:space:]]*$/ { next }
            { unexpected = 1 }
            END {
                if (status) print "NR_NV_ERROR", status
                else if (unexpected) print "NR_NV_ERROR format"
                else if (!cards) print "NR_NV_ERROR empty"
            }'
    }
    fields=index,utilization.gpu,memory.used,memory.total
    detail=temperature.gpu,power.draw,clocks.current.sm,pci.bus_id,driver_version
    nv_records=$(query_nvidia "$fields,$detail,name" NR_NV_DETAIL)
    case "$nv_records" in
        # No valid rows and the driver may have rejected an extended query field.
        'NR_NV_ERROR 1'|'NR_NV_ERROR 2'|'NR_NV_ERROR 3'|'NR_NV_ERROR 6'|'NR_NV_ERROR 13'|'NR_NV_ERROR 255')
            query_nvidia "$fields,name" NR_NVIDIA ;;
        *) printf '%s\n' "$nv_records" ;;
    esac
else
    for nv_device in /dev/nvidia[0-9]* /proc/driver/nvidia/gpus/*/information; do
        if [ -e "$nv_device" ]; then
            printf '%s\n' 'NR_PROBE NVIDIA' 'NR_NV_ERROR missing'
            break
        fi
    done
fi
if command -v npu-smi >/dev/null 2>&1; then
    printf '%s\n' 'NR_PROBE Ascend'
    if npu_rows=$(timeout -k 1s 8s npu-smi info 2>/dev/null); then
        printf '%s\n' "$npu_rows" | awk 'tolower($0) ~ /process[[:space:]]+(id|name|memory)/ {exit}
            /^[[:space:]]*\|/ {sub(/^[[:space:]]*/, ""); print "NR_ASC", $0}'
    fi
fi
printf '\n%s%s\n' NR_ SAMPLED
