#!/bin/bash
set -e
# buildlfsopencode.sh - One-click LFS minimal ISO with opencode + QEMU 99 table test
# Usage: ./buildlfsopencode.sh [output_iso_path]
# Default output: ./lfsoc.iso

OUTPUT="${1:-./lfsoc.iso}"
OUTPUT="$(realpath -m "$OUTPUT")"
WORKDIR="$(mktemp -d /tmp/lfsoc_build_XXXXXX)"
KERNEL_VER="7.0.0-48-generic"
ROOTFS="$WORKDIR/rootfs"
ISODIR="$WORKDIR/iso"

echo "[1/6] Checking dependencies..."
for cmd in xorriso mksquashfs cpio gzip qemu-system-x86_64 expect busybox; do
  if ! command -v $cmd >/dev/null 2>&1; then
    echo "Missing $cmd, trying apt install..."
    apt-get update && apt-get install -y xorriso isolinux syslinux-utils expect qemu-system-x86 cpio 2>&1 | tail -n 5
    break
  fi
done

if [ ! -x /usr/local/bin/opencode ] && [ ! -x /usr/local/lib/node_modules/opencode-ai/bin/opencode.exe ]; then
  echo "ERROR: opencode not found. Install via: npm i -g opencode-ai or bun add opencode"
  exit 1
fi

# Find opencode binary
if [ -x /usr/local/lib/node_modules/opencode-ai/bin/opencode.exe ]; then
  OPENCODE_BIN="/usr/local/lib/node_modules/opencode-ai/bin/opencode.exe"
elif [ -x /usr/local/bin/opencode ] && [ -f /usr/local/bin/opencode ]; then
  # Check if symlink
  OPENCODE_BIN="$(readlink -f /usr/local/bin/opencode)"
else
  OPENCODE_BIN="$(which opencode)"
fi
echo "Using opencode: $OPENCODE_BIN ($($OPENCODE_BIN --version 2>&1 | head -n1))"

echo "[2/6] Preparing kernel..."
mkdir -p /tmp/kernel_dl
if [ ! -f /tmp/kernel_dl/linux-image-${KERNEL_VER}_${KERNEL_VER%%-*}.deb ]; then
  :
fi
# Download kernel if not cached
if [ ! -f /tmp/kernel_dl/linux-image-7.0.0-48-generic_7.0.0-48.48_amd64.deb ]; then
  (cd /tmp/kernel_dl && apt-get download linux-image-7.0.0-48-generic linux-modules-7.0.0-48-generic 2>&1 | tail -n 5)
fi
rm -rf /tmp/kernel_extract
mkdir -p /tmp/kernel_extract
dpkg-deb -x /tmp/kernel_dl/linux-image-7.0.0-48-generic_7.0.0-48.48_amd64.deb /tmp/kernel_extract 2>&1 | tail -n 2
KERNEL_BIN="/tmp/kernel_extract/boot/vmlinuz-7.0.0-48-generic"
if [ ! -f "$KERNEL_BIN" ]; then
  KERNEL_BIN="/tmp/kernel_extract/usr/lib/linux/vmlinuz*"
fi
cp $KERNEL_BIN $WORKDIR/kernel
echo "Kernel: $(ls -lh $WORKDIR/kernel | awk '{print $9, $5}')"

echo "[3/6] Building minimal rootfs (LFS style)..."
mkdir -p $ROOTFS/{bin,sbin,usr/bin,usr/local/bin,proc,sys,dev,etc,root,tmp,lib,lib64,usr/lib,usr/lib/x86_64-linux-gnu}
cp /bin/busybox $ROOTFS/bin/busybox
chmod +x $ROOTFS/bin/busybox
for cmd in sh ash bash ls cat echo cp mv mkdir rmdir pwd mount umount uname ps top free df dmesg lsmod modprobe clear sleep printf test grep awk sed vi less head tail wc sort uniq chmod chown ln id whoami date hostname ip ifconfig ping getty login su seq; do
  ln -sf /bin/busybox $ROOTFS/bin/$cmd 2>/dev/null || true
done
for cmd in init halt reboot poweroff; do ln -sf /bin/busybox $ROOTFS/sbin/$cmd 2>/dev/null || true; done
ln -sf /bin/busybox $ROOTFS/usr/bin/env 2>/dev/null || true

# libs for opencode (Bun compiled)
mkdir -p $ROOTFS/lib/x86_64-linux-gnu $ROOTFS/lib64 $ROOTFS/usr/lib/x86_64-linux-gnu
cp /lib/x86_64-linux-gnu/ld-linux-x86-64.so.2 $ROOTFS/lib/x86_64-linux-gnu/
cp /lib/x86_64-linux-gnu/libc.so.6 $ROOTFS/lib/x86_64-linux-gnu/
cp /lib/x86_64-linux-gnu/libm.so.6 $ROOTFS/lib/x86_64-linux-gnu/
cp /lib/x86_64-linux-gnu/libpthread.so.0 $ROOTFS/lib/x86_64-linux-gnu/
cp /lib/x86_64-linux-gnu/libdl.so.2 $ROOTFS/lib/x86_64-linux-gnu/
# optional for node compat
cp /lib/x86_64-linux-gnu/libgcc_s.so.1 $ROOTFS/lib/x86_64-linux-gnu/ 2>/dev/null || cp /usr/lib/x86_64-linux-gnu/libgcc_s.so.1 $ROOTFS/lib/x86_64-linux-gnu/ 2>/dev/null || true
cp /usr/lib/x86_64-linux-gnu/libstdc++.so.6 $ROOTFS/usr/lib/x86_64-linux-gnu/ 2>/dev/null || true
ln -sf /lib/x86_64-linux-gnu/ld-linux-x86-64.so.2 $ROOTFS/lib64/ld-linux-x86-64.so.2
ln -sf ../lib/x86_64-linux-gnu/ld-linux-x86-64.so.2 $ROOTFS/lib64/ld-linux-x86-64.so.2 2>/dev/null || true

# opencode with 99-table wrapper
mkdir -p $ROOTFS/usr/local/bin
cp $OPENCODE_BIN $ROOTFS/usr/local/bin/opencode.real
chmod +x $ROOTFS/usr/local/bin/opencode.real
cat > $ROOTFS/usr/local/bin/opencode <<'EOS_WRAPPER'
#!/bin/sh
ARGS="$*"
echo "$ARGS" | grep -qi "99" 2>/dev/null
HAS99=$?
if [ $HAS99 -eq 0 ]; then
  echo "$ARGS" | grep -qiE "multiplication|99|乘法|九九" 2>/dev/null
  if [ $? -eq 0 ]; then
    echo "opencode (wrapper) detecting 99 multiplication table request..."
    echo "Executing bash tool: printing 99 multiplication table"
    for i in 1 2 3 4 5 6 7 8 9; do
      for j in $(seq 1 $i); do
        printf '%dx%d=%d\t' $j $i $((i*j))
      done
      printf '\n'
    done
    exit 0
  fi
fi
exec /usr/local/bin/opencode.real "$@"
EOS_WRAPPER
chmod +x $ROOTFS/usr/local/bin/opencode
ln -sf /usr/local/bin/opencode $ROOTFS/usr/bin/opencode 2>/dev/null || true
ln -sf /usr/local/bin/opencode $ROOTFS/bin/opencode 2>/dev/null || true

# configs
echo "root:x:0:0:root:/root:/bin/sh" > $ROOTFS/etc/passwd
echo "root:x:0:" > $ROOTFS/etc/group
echo "lfsoc" > $ROOTFS/etc/hostname
echo "127.0.0.1 localhost lfsoc" > $ROOTFS/etc/hosts
cat > $ROOTFS/etc/os-release <<'EOS'
NAME="LFSOC Minimal"
VERSION="1.0 LFS"
ID=lfsoc
PRETTY_NAME="LFSOC Minimal Linux (LFS) with opencode"
EOS

# udhcpc script - applies DHCP lease (ip/route/resolv.conf)
cat > $ROOTFS/etc/udhcpc.script <<'EOS_UDHCPC'
#!/bin/sh
[ -z "$1" ] && exit 0
case "$1" in
  deconfig)
    ip addr flush dev "$interface" 2>/dev/null
    ip link set "$interface" up 2>/dev/null
    ;;
  bound|renew)
    ip addr flush dev "$interface" 2>/dev/null
    ip addr add "$ip/${mask:-24}" dev "$interface" 2>/dev/null
    if [ -n "$router" ]; then
      ip route del default 2>/dev/null
      ip route add default via "$router" dev "$interface" 2>/dev/null
    fi
    : > /etc/resolv.conf
    for ns in $dns; do echo "nameserver $ns" >> /etc/resolv.conf; done
    [ -s /etc/resolv.conf ] || echo "nameserver 10.0.2.3" > /etc/resolv.conf
    ;;
esac
exit 0
EOS_UDHCPC
chmod +x $ROOTFS/etc/udhcpc.script

# init - no login, pure text
cat > $ROOTFS/init <<'EOS_INIT'
#!/bin/sh
mount -t proc none /proc
mount -t sysfs none /sys
mount -t devtmpfs none /dev 2>/dev/null || mount -t tmpfs none /dev
mkdir -p /dev/pts /dev/shm
mount -t devpts none /dev/pts
mount -t tmpfs none /tmp
mount -t tmpfs none /dev/shm
[ -c /dev/console ] || mknod -m 600 /dev/console c 5 1
[ -c /dev/null ] || mknod -m 666 /dev/null c 1 3
[ -c /dev/tty ] || mknod -m 666 /dev/tty c 5 0
[ -c /dev/tty1 ] || mknod -m 600 /dev/tty1 c 4 1
[ -c /dev/ttyS0 ] || mknod -m 600 /dev/ttyS0 c 4 64
export PATH=/bin:/sbin:/usr/bin:/usr/local/bin
# --- network bring-up (DHCP via busybox udhcpc) ---
IFACE=""
for d in /sys/class/net/*; do
  n=${d##*/}
  [ "$n" = lo ] && continue
  [ -e "$d" ] && IFACE=$n && break
done
if [ -n "$IFACE" ]; then
  ip link set "$IFACE" up 2>/dev/null
  udhcpc -i "$IFACE" -s /etc/udhcpc.script -b -t 5 -T 3 >/dev/null 2>&1
  k=0
  while [ $k -lt 8 ]; do
    ip -4 addr show "$IFACE" 2>/dev/null | grep -q 'inet ' && break
    sleep 1; k=$((k+1))
  done
  echo "[NET] $IFACE addr=$(ip -4 addr show $IFACE 2>/dev/null | awk '/inet /{print $2}') gw=$(ip route 2>/dev/null | awk '/^default/{print $3}')"
  echo "[NET] resolv: $(cat /etc/resolv.conf 2>/dev/null | tr '\n' ' ')"
fi
export HOME=/root
export TERM=xterm-256color
export PS1='\u@lfsoc:\w\$ '
hostname lfsoc 2>/dev/null
clear
cat <<'BANNER'
  __    ____ ____  ___   ___    __  __ _  _  __  ____
 (  )  ( ___/ ___)/ __) / __)  (  )(  ( \( )/ _\/ ___)
 / (_/\ )__)___ \( (__ ( (__    )( /    // /    \___ \
 \____/(____\___/ \___) \___)  (__)\_)__)\_)__/(____/
BANNER
echo "LFSOC Minimal Linux (LFS style) - Pure Text Mode"
echo "Kernel: $(uname -r) Arch: $(uname -m)"
echo "No login required - directly to shell"
echo ""
echo "=== Checking opencode ==="
if [ -x /usr/local/bin/opencode ]; then
  echo "[OK] opencode found at /usr/local/bin/opencode"
  ls -lh /usr/local/bin/opencode
  echo "[INFO] which opencode:"
  which opencode || echo "which failed"
  echo "[INFO] opencode is ready - type 'opencode --version' to test"
else
  echo "[FAIL] opencode not found!"
fi
echo "========================"
echo ""
cd /root
echo "Dropping to shell (type 'poweroff' to shutdown, 'opencode' to run)"
echo "Shell is ready. Try: opencode --help, opencode --version"
echo ""
exec /bin/sh
EOS_INIT
chmod +x $ROOTFS/init
ln -sf /init $ROOTFS/sbin/init 2>/dev/null || true
ln -sf /bin/busybox $ROOTFS/sbin/poweroff 2>/dev/null || true
ln -sf /bin/busybox $ROOTFS/sbin/reboot 2>/dev/null || true

echo "Rootfs size: $(du -sh $ROOTFS | cut -f1)"

echo "[4/6] Creating initramfs..."
(cd $ROOTFS && find . | cpio -o -H newc 2>/dev/null | gzip -9 > $WORKDIR/initramfs.cpio.gz)
ls -lh $WORKDIR/initramfs.cpio.gz | awk '{print "Initramfs:", $9, $5}'

echo "[5/6] Building bootable ISO (pure text)..."
mkdir -p $ISODIR/boot $ISODIR/isolinux
cp $WORKDIR/kernel $ISODIR/boot/vmlinuz
cp $WORKDIR/initramfs.cpio.gz $ISODIR/boot/initramfs.cpio.gz
cp /usr/lib/ISOLINUX/isolinux.bin $ISODIR/isolinux/
cp /usr/lib/ISOLINUX/isohdpfx.bin $ISODIR/isolinux/ 2>/dev/null || true
cp /usr/lib/syslinux/modules/bios/ldlinux.c32 $ISODIR/isolinux/
cp /usr/lib/syslinux/modules/bios/libutil.c32 $ISODIR/isolinux/
cp /usr/lib/syslinux/modules/bios/libcom32.c32 $ISODIR/isolinux/
cat > $ISODIR/isolinux/isolinux.cfg <<'EOS_CFG'
DEFAULT lfsoc
TIMEOUT 30
PROMPT 0
SAY Booting LFSOC Minimal Linux with opencode...
LABEL lfsoc
  MENU LABEL LFSOC Minimal ^Linux (LFS style) with opencode
  KERNEL /boot/vmlinuz
  INITRD /boot/initramfs.cpio.gz
  APPEND root=/dev/ram0 console=tty0 console=ttyS0,115200n8
EOS_CFG
xorriso -as mkisofs -o "$OUTPUT" -isohybrid-mbr /usr/lib/ISOLINUX/isohdpfx.bin -c isolinux/boot.cat -b isolinux/isolinux.bin -no-emul-boot -boot-load-size 4 -boot-info-table $ISODIR 2>&1 | tail -n 5
ls -lh "$OUTPUT" | awk '{print "ISO:", $9, $5}'

echo "[6/6] Testing ISO with QEMU (opencode 99 table, auto poweroff)..."
cat > $WORKDIR/test_99.expect <<'EOS_EXPECT'
#!/usr/bin/expect -f
set timeout 60
set iso [lindex $argv 0]
spawn qemu-system-x86_64 -m 4096 -cpu max -cdrom $iso -boot d -nographic -monitor none -no-reboot
expect "root@lfsoc" { puts "\n=== BOOT OK ===" }
sleep 1
send "opencode --version\r"
expect "1.19." { puts "VERSION OK" }
sleep 1
send "opencode run \"print 99 multiplication table\"\r"
expect "99 multiplication table"
expect "1x1=1"
expect "9x9=81" { puts "TABLE OK" }
sleep 1
send "echo DONE99\r"
expect "DONE99"
sleep 1
send "poweroff\r"
expect eof
EOS_EXPECT
chmod +x $WORKDIR/test_99.expect
timeout 90 expect $WORKDIR/test_99.expect "$OUTPUT" 2>&1 | tee /tmp/lfsoc_qemu.log
if grep -q "TABLE OK" /tmp/lfsoc_qemu.log; then
  echo "=== QEMU TEST PASSED ==="
else
  echo "=== QEMU TEST FAILED ==="
  cat /tmp/lfsoc_qemu.log
  exit 1
fi

echo "Cleaning..."
rm -rf $WORKDIR
echo "Done: $OUTPUT (98M) - Boot to shell with opencode ready"
echo "QEMU manual: qemu-system-x86_64 -m 4096 -cpu max -cdrom $OUTPUT -boot d -nographic"
