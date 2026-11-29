#!/bin/sh
set -e
cd "$(dirname "$0")/.."

KVER=${KVER:-$(ls /lib/modules | grep -- '-lts$' | head -n 1)}
KERNEL=${KERNEL:-/boot/vmlinuz-lts}
TMP=$(mktemp -d)
ROOT=$TMP/root

if [ -z "$KVER" ] || [ ! -f "$KERNEL" ]; then
	echo "Instale o kernel e os headers: apk add linux-lts linux-lts-dev qemu-system-x86_64 busybox-static cpio"
	exit 1
fi

make all KVER="$KVER"

mkdir -p "$ROOT/bin" "$ROOT/proc" "$ROOT/sys" "$ROOT/dev" "$ROOT/tmp" "$ROOT/etc" "$ROOT/zig-kernel-ioctl"
cp /bin/busybox.static "$ROOT/bin/busybox"
cp /etc/alpine-release "$ROOT/etc/"
for f in /usr/bin/strace $(ldd /usr/bin/strace | awk '/=>/ {print $3}') /lib/ld-musl-x86_64.so.1; do
	mkdir -p "$ROOT$(dirname "$f")"
	cp -L "$f" "$ROOT$f"
done
cp zigcalc.ko zigcalc "$ROOT/zig-kernel-ioctl/"
cp -r tests "$ROOT/zig-kernel-ioctl/"

cat > "$ROOT/init" <<'INIT'
#!/bin/busybox sh
/bin/busybox --install -s /bin
mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev
cd /zig-kernel-ioctl
sh tests/test.sh
echo "== INICIO DAS EVIDENCIAS"
tar -cf - docs/evidencias | base64
echo "== FIM DAS EVIDENCIAS"
poweroff -f
INIT
chmod +x "$ROOT/init"
(cd "$ROOT" && find . | cpio -o -H newc 2> /dev/null | gzip > "$TMP/initramfs.gz")

ACEL=""
[ -c /dev/kvm ] && ACEL="-enable-kvm -cpu host"
qemu-system-x86_64 $ACEL -m 512 -smp 4 -kernel "$KERNEL" -initrd "$TMP/initramfs.gz" \
	-append "console=ttyS0 loglevel=4 panic=-1" -nographic -no-reboot | tee "$TMP/console.log"

sed -n '/== INICIO DAS EVIDENCIAS/,/== FIM DAS EVIDENCIAS/p' "$TMP/console.log" | sed '1d;$d' | tr -d '\r' | base64 -d | tar -xf -
rm -rf "$TMP"
echo "Evidências salvas em docs/evidencias"
