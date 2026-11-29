#!/bin/sh
# Run the shipped Expect adapter against a local PTY transcript.
set -eu
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
sed -e "s|/usr/bin/ssh|$tmp/ssh|g" -e 's/^set timeout 16$/set timeout 1/' \
    "${1:-Resources/collect.exp}" > "$tmp/collect.exp"
cat > "$tmp/ssh" <<'SH'
#!/bin/sh
case "$MENU_FIXTURE" in
    shell) printf '[user@login ~]$ ' ;;
    unknown) printf 'Select an asset > ' ;;
    *) printf 'Group list\n 1 Research\n 1 / 1\n' ;;
esac
IFS= read -r slot || exit
case "$MENU_FIXTURE" in
    device) printf 'Choose a device > ' ;;
    *) printf 'Device list\n 1 192.0.2.1 worker\n 1 / 1\n' ;;
esac
IFS= read -r slot || exit
case "$MENU_FIXTURE" in
    account) printf 'Choose an account > ' ;;
    *) printf 'Account list\n 1 [ ssh : 22 ] user\n 1 / 1\n' ;;
esac
IFS= read -r slot || exit
case "$MENU_FIXTURE" in
    terminal) printf 'Connecting to the worker...' ;;
    worker) printf '[user@worker ~]$ ' ;;
    *) printf 'user@worker:~$ ' ;;
esac
while IFS= read -r line; do
    if [ "$line" = NR_SAMPLE_INPUT ]; then
        printf '\nNR_CPU 25\nNR_SAMPLED\n'
        exit
    fi
done
SH
chmod +x "$tmp/ssh"
printf ':\n' > "$tmp/sensor"
run() {
    MENU_FIXTURE="$1" /usr/bin/expect "$tmp/collect.exp" menu bastion unused \
        Research user worker "$tmp/sensor" 192.0.2.1 > "$tmp/out" 2>&1
}
failure() {
    if run "$1"; then echo "expected failure for $1" >&2; exit 1; fi
    grep -F "$2" "$tmp/out" >/dev/null || { cat "$tmp/out" >&2; exit 1; }
}
failure shell '命令行'
failure unknown 'Group list'
failure device 'Device list'
failure account 'Account list'
failure terminal '节点命令行'
for fixture in worker classic; do
    run "$fixture"
    grep -q '^NR_CPU 25' "$tmp/out"
done
echo 'Bastion menu checks passed.'
