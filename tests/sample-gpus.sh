#!/bin/sh
# Exercise the shipped probe with an isolated PATH, including on Macs without GPU drivers.
set -eu
sensor=${1:-Resources/sample.sh}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
bin="$tmp/bin"
mkdir "$bin"
# Redirect driver locations into the fixture so the probe never uses host GPUs.
mkdir -p "$tmp/container-bin" "$tmp/wsl-lib" "$tmp/dev" "$tmp/driver-gpus"
sed -e "s|/usr/local/nvidia/bin|$tmp/container-bin|g" \
    -e "s|/usr/lib/wsl/lib|$tmp/wsl-lib|g" \
    -e "s|/dev/nvidia|$tmp/dev/nvidia|g" \
    -e "s|/proc/driver/nvidia/gpus|$tmp/driver-gpus|g" "$sensor" > "$tmp/sample.sh"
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
    PATH="$bin" /bin/sh "$tmp/sample.sh" > "$tmp/out" 2>"$tmp/err"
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
if grep -q '^NR_NV_ERROR' "$tmp/out"; then exit 1; fi
for dir in "$tmp/container-bin" "$tmp/wsl-lib"; do
    mv "$bin/nvidia-smi" "$dir/"
    sample
    grep -q '^NR_NVIDIA 0, 0, 0, 81920,' "$tmp/out"
    mv "$dir/nvidia-smi" "$bin/"
done
mv "$bin/nvidia-smi" "$tmp/saved-smi"
touch "$tmp/dev/nvidia0"
sample
grep -qx 'NR_NV_ERROR missing' "$tmp/out"
rm "$tmp/dev/nvidia0"
mv "$tmp/saved-smi" "$bin/nvidia-smi"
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
for rc in 4 9 12 124 137 255; do
    printf '#!/bin/sh\nexit %s\n' "$rc" > "$bin/nvidia-smi"
    sample
    grep -qx "NR_NV_ERROR $rc" "$tmp/out"
    grep -q '^0 MTT GPU' "$tmp/out"
done
cat > "$bin/nvidia-smi" <<'SH'
#!/bin/sh
printf '%s\n' '2, 0, 0, 4096, 42, 36.5, 450, 0000:03:00.0, 560, NVIDIA GPU'
echo 'Unable to determine the device handle for GPU 1' >&2
exit 15
SH
sample
grep -q '^NR_NV_DETAIL 2, 0, 0, 4096,' "$tmp/out"
grep -qx 'NR_NV_ERROR 15' "$tmp/out"
if grep -q 'Unable to determine' "$tmp/out"; then exit 1; fi
sed -i.bak '/^exit 15$/d' "$bin/nvidia-smi"
sample
grep -q '^NR_NV_DETAIL 2,' "$tmp/out"
grep -qx 'NR_NV_ERROR format' "$tmp/out"
printf '#!/bin/sh\necho "No devices were found"\n' > "$bin/nvidia-smi"
sample
grep -qx 'NR_NV_ERROR empty' "$tmp/out"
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
