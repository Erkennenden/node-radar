#!/bin/sh
# Exercise the real adapter using a local SSH stand-in.
set -eu
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
sed "s|/usr/bin/ssh|$tmp/ssh|g" "${1:-Resources/collect.exp}" > "$tmp/collect.exp"
cat > "$tmp/ssh" <<'SH'
#!/bin/sh
set -eu
printf '%s\n' "$@" > "$SSH_CALL"
while [ "$1" != -- ]; do shift; done
shift
if [ "$1" = alice@gpu.example ]; then
    [ "$2" = /bin/sh ] && [ "$3" = -s ] && [ "$#" = 3 ] || exit 2
    exec /bin/sh -s
fi
[ "$1" = second-worker ] || exit 3
/bin/sh -c "$2"
SH
chmod +x "$tmp/ssh"
export SSH_CALL="$tmp/args"
cat > "$tmp/probe" <<'SH'
printf '\nNR_CPU 5\nNR_NVIDIA 0, 0, 0, 4096, GPU\n'
if [ "$GPU_COUNT" = 2 ]; then printf 'NR_NVIDIA 1, 27, 20, 4096, GPU\n'; fi
printf 'NR_SAMPLED\n'
SH
for GPU_COUNT in 1 2; do
    export GPU_COUNT
    /usr/bin/expect "$tmp/collect.exp" direct alice@gpu.example "$tmp/master" '' '' ignored "$tmp/probe" '' > "$tmp/out"
    grep -qx -- '-S' "$SSH_CALL"
    grep -Fxq "$tmp/master" "$SSH_CALL"
    grep -Fxq 'ProxyCommand=/usr/bin/false' "$SSH_CALL"
    if grep -Eq 'ignored| -W ' "$SSH_CALL"; then exit 1; fi
    grep -q '^NR_CPU 5' "$tmp/out"
    [ "$(grep -c '^NR_NVIDIA ' "$tmp/out")" = "$GPU_COUNT" ]
done
/usr/bin/expect "$tmp/collect.exp" direct alice@gpu.example "$tmp/master" '' '' ignored "$tmp/probe" '' 2222 > "$tmp/out"
awk '/^-p$/ { getline; if ($0 == "2222") found=1 } END {exit !found}' "$SSH_CALL"
grep -q '^NR_CPU 5' "$tmp/out"
/usr/bin/expect "$tmp/collect.exp" jump login.example "$tmp/master" '' '' second-worker "$tmp/probe" '' > "$tmp/out"
grep -q ' -W .*login.example' "$SSH_CALL"
grep -q '^NR_CPU 5' "$tmp/out"
echo 'Direct and jump SSH transport checks passed.'
