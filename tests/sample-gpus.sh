#!/bin/sh
# Exercise the shipped probe with an isolated PATH, including on Macs without GPU drivers.
set -eu
sensor=${1:-Resources/sample.sh}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
bin="$tmp/bin"
mkdir "$bin"
for tool in sed head awk; do ln -s "$(command -v "$tool")" "$bin/$tool"; done
ln -s /usr/bin/true "$bin/sleep"
cat > "$bin/timeout" <<'SH'
#!/bin/sh
if [ "$1" = '-k' ]; then shift 2; fi
shift
exec "$@"
SH
chmod +x "$bin/timeout"
sample() {
    PATH="$bin" /bin/sh "$sensor" > "$tmp/out" 2>"$tmp/err"
    grep -qx 'NR_SAMPLED' "$tmp/out"
}
sample
if grep -q '^NR_PROBE' "$tmp/out"; then exit 1; fi
cat > "$bin/nvidia-smi" <<'SH'
#!/bin/sh
[ "$#" = 2 ] &&
    [ "$1" = '--query-gpu=index,utilization.gpu,memory.used,memory.total,name' ] &&
    [ "$2" = '--format=csv,noheader,nounits' ] || exit 2
printf '%s\n' '0, 0, 0, 81920, NVIDIA A100'
SH
chmod +x "$bin/nvidia-smi"
sample
grep -qx 'NR_NVIDIA 0, 0, 0, 81920, NVIDIA A100' "$tmp/out"
cat > "$bin/mthreads-gmi" <<'SH'
#!/bin/sh
printf '%s\n' '0 MTT GPU |0000:31:00.0 |0% 0MiB(81920MiB)'
SH
chmod +x "$bin/mthreads-gmi"
sample
grep -qx 'NR_PROBE NVIDIA' "$tmp/out"
grep -qx 'NR_PROBE MUSA' "$tmp/out"
grep -q '^0 MTT GPU' "$tmp/out"
grep -q '^NR_NVIDIA 0,' "$tmp/out"
printf '#!/bin/sh\nexit 9\n' > "$bin/nvidia-smi"
sample
grep -qx 'NR_PROBE NVIDIA' "$tmp/out"
grep -q '^0 MTT GPU' "$tmp/out"
if grep -q '^NR_NVIDIA ' "$tmp/out"; then exit 1; fi
cat > "$bin/nvidia-smi" <<'SH'
#!/bin/sh
[ "$1" = '--query-gpu=index,utilization.gpu,memory.used,memory.total,temperature.gpu,power.draw,clocks.current.sm,pci.bus_id,driver_version,name' ] || exit 2
printf '%s\n' '0, 0, 0, 4096, 42, 36.5, 450, 0000:03:00.0, 560, NVIDIA GPU'
SH
cat > "$bin/npu-smi" <<'SH'
#!/bin/sh
[ "$1" = 'info' ] || exit 2
printf '%s\n' '| Chip Device | Bus-Id | AICore(%) Memory-Usage(MB) |' \
  '| 1 310P | OK | 12 40 0/0 |' '| 0 1 | 0000:03:00.0 | 0 0/8000 |' \
  '| NPU | Process id | Process name |' '| 1 | 222 | PRIVATE_PROCESS |'
SH
chmod +x "$bin/npu-smi"
sample
grep -q '^NR_PROBE Ascend$' "$tmp/out"
grep -q '^NR_NV_DETAIL 0, 0, 0, 4096, 42,' "$tmp/out"
grep -q '^NR_ASC | 0 1 |' "$tmp/out"
if grep -q PRIVATE_PROCESS "$tmp/out"; then exit 1; fi
echo 'GPU probe checks passed.'
