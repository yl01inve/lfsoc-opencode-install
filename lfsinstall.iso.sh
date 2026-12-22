#!/bin/bash
set -e
# lfsinstall.iso.sh - Build a minimal *installable* LFS system ISO with opencode.
# Adds a real bash + disk tools (sfdisk/mkfs.ext4/lsblk/blkid/extlinux) + DHCP,
# and an opencode wrapper that auto-approves permissions in `opencode run`.
# Usage: ./lfsinstall.iso.sh [output_iso]

OUTPUT="${1:-./lfsinstall.iso}"
OUTPUT="$(realpath -m "$OUTPUT")"
WORKDIR="$(mktemp -d /tmp/lfsinstall_build_XXXXXX)"
# Ubuntu 常態通用：優先使用環境變數 KERNEL_VER，否則自動取本機 uname -r
# 在一般 Ubuntu 安裝中 /boot/vmlinuz-$(uname -r) 已存在，無需固定版本
KERNEL_VER="${KERNEL_VER:-$(uname -r)}"
# 若 KERNEL_VER 仍為空或測試發現 apt 無此版本，後續會自動回落到最新可用 linux-image
if [ -z "$KERNEL_VER" ] || [ "$KERNEL_VER" = "generic" ]; then KERNEL_VER="$(uname -r)"; fi
ROOTFS="$WORKDIR/rootfs"
ISODIR="$WORKDIR/iso"

echo "[1/7] Checking and auto-installing dependencies..."

# -- sudo detection
SUDO=""
if [ "$(id -u)" -ne 0 ]; then
  if command -v sudo >/dev/null 2>&1; then SUDO="sudo"; else echo "[WARN] Not root and sudo not found, may fail to install deps"; fi
fi

# -- package manager detection
PKG_MGR=""
if command -v apt-get >/dev/null 2>&1; then PKG_MGR="apt"
elif command -v dnf >/dev/null 2>&1; then PKG_MGR="dnf"
elif command -v yum >/dev/null 2>&1; then PKG_MGR="yum"
elif command -v pacman >/dev/null 2>&1; then PKG_MGR="pacman"
elif command -v apk >/dev/null 2>&1; then PKG_MGR="apk"
elif command -v zypper >/dev/null 2>&1; then PKG_MGR="zypper"
fi

install_pkg_apt() {
  echo "[deps] apt installing: $*"
  $SUDO apt-get update -qq 2>&1 | tail -n 2
  $SUDO apt-get install -y -qq "$@" 2>&1 | tail -n 5
}

install_pkg() {
  case "$PKG_MGR" in
    apt) install_pkg_apt "$@" ;;
    dnf) $SUDO dnf install -y "$@" 2>&1 | tail -n 5 ;;
    yum) $SUDO yum install -y "$@" 2>&1 | tail -n 5 ;;
    pacman) $SUDO pacman -Sy --noconfirm "$@" 2>&1 | tail -n 5 ;;
    apk) $SUDO apk add "$@" 2>&1 | tail -n 5 ;;
    zypper) $SUDO zypper install -y "$@" 2>&1 | tail -n 5 ;;
    *) echo "[ERROR] No supported package manager ($PKG_MGR) to install $*"; return 1 ;;
  esac
}

need_pkg_for_cmd() {
  case "$1" in
    xorriso) echo "xorriso" ;;
    cpio) echo "cpio" ;;
    gzip) echo "gzip" ;;
    qemu-system-x86_64) case "$PKG_MGR" in apt) echo "qemu-system-x86";; dnf|yum) echo "qemu-system-x86-core";; pacman) echo "qemu-system-x86";; apk) echo "qemu-system-x86_64";; *) echo "qemu";; esac ;;
    expect) echo "expect" ;;
    busybox) echo "busybox" ;;
    sfdisk|fdisk|lsblk|blkid) case "$PKG_MGR" in apt) echo "util-linux";; *) echo "util-linux";; esac ;;
    mkfs.ext4|mke2fs) case "$PKG_MGR" in apt) echo "e2fsprogs";; *) echo "e2fsprogs";; esac ;;
    extlinux) case "$PKG_MGR" in apt) echo "syslinux syslinux-common";; pacman) echo "syslinux";; *) echo "syslinux";; esac ;;
    isolinux.bin) case "$PKG_MGR" in apt) echo "isolinux syslinux-utils";; *) echo "syslinux";; esac ;;
    dpkg-deb) case "$PKG_MGR" in apt) echo "dpkg";; *) echo "";; esac ;;
    *) echo "" ;;
  esac
}

ensure_cmd() {
  local cmd="$1"
  if command -v "$cmd" >/dev/null 2>&1; then return 0; fi
  if [ "$cmd" = "isolinux.bin" ]; then
    for p in /usr/lib/ISOLINUX/isolinux.bin /usr/share/syslinux/isolinux.bin /usr/lib/syslinux/bios/isolinux.bin; do [ -f "$p" ] && return 0; done
  fi
  local pkg
  pkg=$(need_pkg_for_cmd "$cmd")
  if [ -z "$pkg" ]; then echo "[deps] No package mapping for $cmd, skipping auto-install"; return 1; fi
  echo "[deps] Missing $cmd -> installing $pkg"
  install_pkg $pkg || { echo "[ERROR] Failed to install $cmd ($pkg)"; return 1; }
  command -v "$cmd" >/dev/null 2>&1 || { [ -f "/usr/lib/ISOLINUX/isolinux.bin" ] || [ -f "/usr/share/syslinux/isolinux.bin" ]; } || { echo "[ERROR] Still missing $cmd after install"; return 1; }
}

for cmd in xorriso cpio gzip qemu-system-x86_64 expect busybox sfdisk mkfs.ext4 blkid extlinux; do
  ensure_cmd "$cmd" || true
done
ensure_cmd "isolinux.bin" || true

ensure_opencode() {
  if [ -x /usr/local/lib/node_modules/opencode-ai/bin/opencode.exe ] || [ -x /usr/local/bin/opencode.real ] || command -v opencode >/dev/null 2>&1; then return 0; fi
  echo "[deps] opencode not found -> trying to install via npm/bun"
  if ! command -v npm >/dev/null 2>&1 && ! command -v bun >/dev/null 2>&1; then
    echo "[deps] npm/bun not found, installing nodejs/npm"
    case "$PKG_MGR" in
      apt) install_pkg nodejs npm || install_pkg nodejs ;;
      dnf|yum) install_pkg nodejs npm || install_pkg nodejs ;;
      pacman) install_pkg nodejs npm ;;
      apk) install_pkg nodejs npm ;;
      *) echo "[ERROR] Cannot install nodejs without package manager"; return 1 ;;
    esac
  fi
  if command -v npm >/dev/null 2>&1; then
    echo "[deps] npm installing opencode-ai..."
    $SUDO npm i -g opencode-ai 2>&1 | tail -n 10
  elif command -v bun >/dev/null 2>&1; then
    echo "[deps] bun installing opencode-ai..."
    bun add -g opencode-ai 2>&1 | tail -n 10
    $SUDO bun add -g opencode-ai 2>&1 | tail -n 10 || true
  else
    echo "[ERROR] npm/bun still not found, cannot install opencode"; return 1
  fi
  if ! command -v opencode >/dev/null 2>&1; then
    echo "[WARN] opencode still not found after npm install, checking npm list"
    npm list -g opencode-ai 2>&1 | head -n 5
  fi
}

ensure_opencode || { echo "[ERROR] opencode is required but auto-install failed. Please install manually: npm i -g opencode-ai"; exit 1; }

if [ -x /usr/local/lib/node_modules/opencode-ai/bin/opencode.exe ]; then
  OPENCODE_BIN="/usr/local/lib/node_modules/opencode-ai/bin/opencode.exe"
elif [ -x /usr/local/bin/opencode.real ]; then
  OPENCODE_BIN="/usr/local/bin/opencode.real"
else
  OPENCODE_BIN="$(readlink -f "$(command -v opencode)" 2>/dev/null || command -v opencode)"
fi
if [ ! -x "$OPENCODE_BIN" ] && ! "$OPENCODE_BIN" --version >/dev/null 2>&1; then
  echo "[ERROR] opencode binary not executable: $OPENCODE_BIN"; exit 1
fi
echo "Using opencode: $OPENCODE_BIN ($($OPENCODE_BIN --version 2>&1 | head -n1))"

echo "[2/7] Preparing kernel..."
mkdir -p /tmp/kernel_dl
KERNEL_BIN=""
for cand in "/boot/vmlinuz-$(uname -r)" "/boot/vmlinuz" "/lib/modules/$(uname -r)/vmlinuz" "/usr/lib/linux/vmlinuz-$(uname -r)"; do
  if [ -f "$cand" ] && [ -r "$cand" ]; then echo "[kernel] Found host kernel: $cand"; $SUDO cp "$cand" $WORKDIR/kernel 2>/dev/null && KERNEL_BIN="$WORKDIR/kernel" && break; fi
  # try with sudo cat fallback
  if $SUDO test -f "$cand" 2>/dev/null; then echo "[kernel] Found host kernel (via sudo): $cand"; $SUDO cat "$cand" > $WORKDIR/kernel 2>/dev/null && KERNEL_BIN="$WORKDIR/kernel" && break; fi
done
if [ -z "$KERNEL_BIN" ]; then
  if [ "$PKG_MGR" = "apt" ] && command -v apt-get >/dev/null 2>&1; then
    echo "[kernel] Host kernel not found, trying apt download linux-image-${KERNEL_VER}"
    # 先試直接下載指定版本
    [ -f /tmp/kernel_dl/linux-image-${KERNEL_VER}_${KERNEL_VER%%-*}.deb ] || (cd /tmp/kernel_dl && $SUDO apt-get download linux-image-${KERNEL_VER} 2>&1 | tail -n 5) || true
    # 若失敗（常見於 Ubuntu 通用環境版本命名差異），自動搜尋最新可用 linux-image
    if ! ls /tmp/kernel_dl/linux-image-${KERNEL_VER}_*.deb >/dev/null 2>&1; then
      echo "[kernel] Specified KERNEL_VER $KERNEL_VER not in apt, searching latest available..."
      LATEST_PKG=$(apt-cache search "^linux-image-[0-9][0-9]*\.[0-9]" 2>/dev/null | grep -E "linux-image-[0-9]+\.[0-9]+\.[0-9]+-[0-9]+-generic" | cut -d' ' -f1 | sort -V | tail -1)
      if [ -z "$LATEST_PKG" ]; then
        # fallback via linux-image-generic 依賴
        LATEST_PKG=$(apt-cache depends linux-image-generic 2>/dev/null | grep -E "Depends: linux-image-" | head -1 | awk '{print $2}')
      fi
      if [ -n "$LATEST_PKG" ]; then
        echo "[kernel] Found latest $LATEST_PKG, downloading..."
        KERNEL_VER="${LATEST_PKG#linux-image-}"
        (cd /tmp/kernel_dl && $SUDO apt-get download "$LATEST_PKG" 2>&1 | tail -n 5) || true
      fi
    fi
    if ls /tmp/kernel_dl/linux-image-${KERNEL_VER}_*.deb >/dev/null 2>&1; then
      if [ ! -f /tmp/kernel_extract/boot/vmlinuz-${KERNEL_VER} ]; then
        $SUDO rm -rf /tmp/kernel_extract && $SUDO mkdir -p /tmp/kernel_extract
        $SUDO dpkg-deb -x /tmp/kernel_dl/linux-image-${KERNEL_VER}_*.deb /tmp/kernel_extract 2>&1 | tail -n 2
      fi
      if $SUDO test -f /tmp/kernel_extract/boot/vmlinuz-${KERNEL_VER}; then
        $SUDO cp /tmp/kernel_extract/boot/vmlinuz-${KERNEL_VER} $WORKDIR/kernel && $SUDO chmod 644 $WORKDIR/kernel && KERNEL_BIN="$WORKDIR/kernel"
      fi
    fi
    # 最後 fallback：若 extract 後仍無，試直接從已下載 deb 中任一 vmlinuz
    if [ -z "$KERNEL_BIN" ] && ls /tmp/kernel_dl/linux-image-*.deb >/dev/null 2>&1; then
      for deb in /tmp/kernel_dl/linux-image-*.deb; do
        $SUDO dpkg-deb -x "$deb" /tmp/kernel_extract 2>/dev/null || true
        VMLINUZ=$(find /tmp/kernel_extract/boot -name "vmlinuz-*" 2>/dev/null | head -1)
        if [ -n "$VMLINUZ" ]; then $SUDO cp "$VMLINUZ" $WORKDIR/kernel && KERNEL_BIN="$WORKDIR/kernel" && break; fi
      done
    fi
  fi
fi
if [ -z "$KERNEL_BIN" ] || [ ! -f "$WORKDIR/kernel" ]; then
  # try sudo test as fallback
  if $SUDO test -f "$WORKDIR/kernel" 2>/dev/null; then KERNEL_BIN="$WORKDIR/kernel"; $SUDO chmod 644 $WORKDIR/kernel 2>/dev/null; fi
fi
if [ -z "$KERNEL_BIN" ] || ! $SUDO test -f "$WORKDIR/kernel" 2>/dev/null && [ ! -f "$WORKDIR/kernel" ]; then
  echo "[ERROR] Kernel not found. Tried host /boot/vmlinuz and apt download ${KERNEL_VER}. Please set KERNEL_VER to an available version or place a kernel at /boot/vmlinuz"; exit 1
fi
# ensure readable
$SUDO chmod 644 $WORKDIR/kernel 2>/dev/null || chmod 644 $WORKDIR/kernel 2>/dev/null || true
echo "Kernel: $(ls -lh $WORKDIR/kernel | awk '{print $5}')"

echo "[3/7] Building minimal rootfs (LFS style)..."
mkdir -p $ROOTFS/{bin,sbin,usr/bin,usr/sbin,usr/local/bin,proc,sys,dev,etc,root,tmp,lib,lib64,usr/lib,usr/lib/x86_64-linux-gnu,run,var}
cp /bin/busybox $ROOTFS/bin/busybox
chmod +x $ROOTFS/bin/busybox
for cmd in sh ash ls cat echo cp mv mkdir rmdir pwd mount umount uname ps top free df dmesg lsmod modprobe clear sleep printf test grep awk sed vi less head tail wc sort uniq chmod chown ln id whoami date hostname ip ifconfig ping getty login su seq dd fdisk tar gzip zcat cpio nc wget route mdev find xargs tr cut od; do
  ln -sf /bin/busybox $ROOTFS/bin/$cmd 2>/dev/null || true
done
for cmd in init halt reboot poweroff swapon mkswap; do ln -sf /bin/busybox $ROOTFS/sbin/$cmd 2>/dev/null || true; done
ln -sf /bin/busybox $ROOTFS/usr/bin/env 2>/dev/null || true

# base libs
L=/usr/lib/x86_64-linux-gnu
mkdir -p $ROOTFS/lib/x86_64-linux-gnu $ROOTFS/lib64 $ROOTFS$L
cp /lib/x86_64-linux-gnu/ld-linux-x86-64.so.2 $ROOTFS/lib/x86_64-linux-gnu/
cp -L /lib/x86_64-linux-gnu/libc.so.6 $ROOTFS/lib/x86_64-linux-gnu/
cp -L /lib/x86_64-linux-gnu/libm.so.6 $ROOTFS/lib/x86_64-linux-gnu/ 2>/dev/null || true
cp -L /lib/x86_64-linux-gnu/libpthread.so.0 $ROOTFS/lib/x86_64-linux-gnu/ 2>/dev/null || true
cp -L /lib/x86_64-linux-gnu/libdl.so.2 $ROOTFS/lib/x86_64-linux-gnu/ 2>/dev/null || true
ln -sf /lib/x86_64-linux-gnu/ld-linux-x86-64.so.2 $ROOTFS/lib64/ld-linux-x86-64.so.2

# copy a host binary plus its shared-library dependencies into the rootfs
copy_bin() {
  for bin in "$@"; do
    [ -e "$bin" ] || continue
    real="$(readlink -f "$bin")"
    mkdir -p "$ROOTFS$(dirname "$bin")"
    cp -Lf "$real" "$ROOTFS$bin" && chmod +x "$ROOTFS$bin"
    ldd "$bin" 2>/dev/null | grep -oE '/[^ ]+\.so[^ ]*' | sort -u | while read -r lib; do
      [ -e "$lib" ] || continue
      mkdir -p "$ROOTFS$(dirname "$lib")"
      cp -Lf "$lib" "$ROOTFS$lib" 2>/dev/null || true
    done
  done
}

echo "[4/7] Adding real bash + disk/install tools..."
copy_bin /bin/bash
copy_bin "$(command -v sfdisk)" "$(command -v fdisk)" "$(command -v lsblk)" "$(command -v blkid)" \
         "$(command -v mkfs.ext4)" "$(command -v mke2fs)" "$(command -v extlinux)"
# extlinux needs its modules + MBR at runtime
for syslinux_src in /usr/lib/syslinux /usr/share/syslinux /usr/lib/syslinux/bios; do [ -d "$syslinux_src" ] && cp -a "$syslinux_src" $ROOTFS/usr/lib/ 2>/dev/null && break; done
[ -d /usr/lib/syslinux ] && cp -a /usr/lib/syslinux $ROOTFS/usr/lib/ 2>/dev/null || true
[ -d /usr/share/syslinux ] && cp -a /usr/share/syslinux $ROOTFS/usr/lib/ 2>/dev/null || true

# kernel + bootloader assets available INSIDE the running system,
# so the agent can copy them onto the target disk and make it bootable.
mkdir -p $ROOTFS/boot $ROOTFS/usr/lib/lfs
cp $WORKDIR/kernel $ROOTFS/boot/vmlinuz
cp $WORKDIR/kernel $ROOTFS/usr/lib/lfs/vmlinuz
for mbr in /usr/lib/syslinux/mbr/mbr.bin /usr/share/syslinux/mbr.bin /usr/lib/syslinux/bios/mbr.bin; do [ -f "$mbr" ] && cp "$mbr" $ROOTFS/usr/lib/lfs/mbr.bin 2>/dev/null && break; done
for ld in /usr/lib/syslinux/modules/bios/ldlinux.c32 /usr/share/syslinux/ldlinux.c32 /usr/lib/syslinux/bios/ldlinux.c32; do [ -f "$ld" ] && cp "$ld" $ROOTFS/usr/lib/lfs/ldlinux.c32 2>/dev/null && break; done
cp /usr/lib/syslinux/mbr/mbr.bin $ROOTFS/usr/lib/lfs/mbr.bin 2>/dev/null || true
cp /usr/lib/syslinux/modules/bios/ldlinux.c32 $ROOTFS/usr/lib/lfs/ldlinux.c32 2>/dev/null || true
cat > $ROOTFS/root/SYSTEM-INFO.txt <<'EOS_INFO'
LFSOC Installable system - resources for installing a bootable minimal Linux to a disk.

Kernel image        : /boot/vmlinuz        (also /usr/lib/lfs/vmlinuz)
Bootloader          : /usr/bin/extlinux    (syslinux modules: /usr/lib/syslinux)
MBR boot code       : /usr/lib/syslinux/mbr/mbr.bin  (also /usr/lib/lfs/mbr.bin)
SYSLINUX COM32      : /usr/lib/syslinux/modules/bios/ldlinux.c32 (also /usr/lib/lfs/ldlinux.c32)
Disk tools          : sfdisk, fdisk, mkfs.ext4/mke2fs, lsblk, blkid, mount/umount, dd (busybox)

Kernel built-ins (no modules, no initramfs required):
  ext4/ext2/ext3, devtmpfs, IDE (ata_piix -> /dev/sda), virtio-blk, virtio-net, iso9660 is NOT built in.
  => The kernel can boot directly from an ext4 root partition (root=/dev/sda1) with no initramfs.
  => Boot the installed system with root=/dev/sda1 (device path). With no initramfs the kernel
     cannot resolve root=LABEL=... / root=UUID=..., so use the device path.
EOS_INFO

# opencode + auto-approve wrapper
mkdir -p $ROOTFS/usr/local/bin $ROOTFS/usr/local/lib/node_modules
cp "$OPENCODE_BIN" $ROOTFS/usr/local/bin/opencode.real
chmod +x $ROOTFS/usr/local/bin/opencode.real
cat > $ROOTFS/usr/local/bin/opencode <<'EOS_WRAPPER'
#!/bin/sh
# Non-interactive agent runs auto-approve permissions unless explicitly denied.
if [ "$1" = "run" ]; then
  shift
  exec /usr/local/bin/opencode.real run --auto "$@"
fi
exec /usr/local/bin/opencode.real "$@"
EOS_WRAPPER
chmod +x $ROOTFS/usr/local/bin/opencode
ln -sf /usr/local/bin/opencode $ROOTFS/usr/bin/opencode 2>/dev/null || true
ln -sf /usr/local/bin/opencode $ROOTFS/bin/opencode 2>/dev/null || true

echo "[5/7] Writing configs + init..."
echo "root:x:0:0:root:/root:/bin/sh" > $ROOTFS/etc/passwd
echo "root:x:0:" > $ROOTFS/etc/group
echo "lfsoc" > $ROOTFS/etc/hostname
echo "127.0.0.1 localhost lfsoc" > $ROOTFS/etc/hosts
cat > $ROOTFS/etc/os-release <<'EOS'
NAME="LFSOC Installable"
VERSION="1.0 LFS"
ID=lfsoc
PRETTY_NAME="LFSOC Minimal Installable Linux (LFS) with opencode"
EOS
cat > $ROOTFS/etc/profile <<'EOS'
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
EOS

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

cat > $ROOTFS/init <<'EOS_INIT'
#!/bin/sh
mount -t proc none /proc
mount -t sysfs none /sys
mount -t devtmpfs none /dev 2>/dev/null || mount -t tmpfs none /dev
mkdir -p /dev/pts /dev/shm /run
mount -t devpts none /dev/pts
mount -t tmpfs none /tmp
mount -t tmpfs none /dev/shm
mount -t tmpfs none /run
[ -c /dev/console ] || mknod -m 600 /dev/console c 5 1
[ -c /dev/null ] || mknod -m 666 /dev/null c 1 3
[ -c /dev/tty ] || mknod -m 666 /dev/tty c 5 0
[ -c /dev/tty1 ] || mknod -m 600 /dev/tty1 c 4 1
[ -c /dev/ttyS0 ] || mknod -m 600 /dev/ttyS0 c 4 64
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export HOME=/root
export TERM=xterm-256color
export PS1='\u@lfsoc:\w\$ '
hostname lfsoc 2>/dev/null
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
clear
cat <<'BANNER'
  __    ____ ____  ___   ___    __  __ _  _  __  ____
 (  )  ( ___/ ___)/ __) / __)  (  )(  ( \( )/ _\/ ___)
 / (_/\ )__)___ \( (__ ( (__    )( /    // /    \___ \
 \____/(____\___/ \___) \___)  (__)\_)__)\_)__/(____/
BANNER
echo "LFSOC Minimal Installable Linux (LFS style) - Pure Text Mode"
echo "Kernel: $(uname -r) Arch: $(uname -m)"
echo ""
echo "=== Toolchain check ==="
for t in bash sfdisk mkfs.ext4 lsblk blkid extlinux opencode; do
  p=$(command -v $t 2>/dev/null); [ -n "$p" ] && echo "[OK] $t -> $p" || echo "[--] $t missing"
done
[ -f /boot/vmlinuz ] && echo "[OK] kernel -> /boot/vmlinuz ($(ls -lh /boot/vmlinuz | awk '{print $5}'))" || echo "[--] /boot/vmlinuz missing"
[ -f /usr/lib/syslinux/mbr/mbr.bin ] && echo "[OK] mbr.bin" || echo "[--] mbr.bin missing"
echo "======================="
cd /root
echo "Dropping to shell (opencode to run, poweroff to shutdown)"
# Ensure console is usable even when ttyS0 missing (VirtualBox without serial): try to reopen
if [ ! -c /dev/console ] || ! exec 0</dev/console 2>/dev/null; then
  exec 0</dev/tty0 2>/dev/null || exec 0</dev/tty1 2>/dev/null || true
fi
# Keep PID1 alive even if sh exits: respawn loop
while true; do
  setsid cttyhack sh 2>/dev/null || /bin/sh
  echo "[init] shell exited, respawning in 1s (type poweroff to halt)"
  sleep 1
done
EOS_INIT
chmod +x $ROOTFS/init
ln -sf /init $ROOTFS/sbin/init 2>/dev/null || true

echo "Rootfs size: $(du -sh $ROOTFS | cut -f1)"

echo "[6/7] Creating initramfs + ISO..."
(cd $ROOTFS && find . | cpio -o -H newc 2>/dev/null | gzip -9 > $WORKDIR/initramfs.cpio.gz)
mkdir -p $ISODIR/boot $ISODIR/isolinux
cp $WORKDIR/kernel $ISODIR/boot/vmlinuz
cp $WORKDIR/initramfs.cpio.gz $ISODIR/boot/initramfs.cpio.gz
# -- locate isolinux/syslinux files portably
find_syslinux_file() {
  for cand in "/usr/lib/ISOLINUX/$1" "/usr/share/syslinux/$1" "/usr/lib/syslinux/bios/$1" "/usr/lib/syslinux/$1" "/usr/lib/syslinux/modules/bios/$1"; do
    [ -f "$cand" ] && echo "$cand" && return 0
  done
  return 1
}
ISOLINUX_BIN=$(find_syslinux_file isolinux.bin || echo "/usr/lib/ISOLINUX/isolinux.bin")
ISOHDPFX_BIN=$(find_syslinux_file isohdpfx.bin || echo "/usr/lib/ISOLINUX/isohdpfx.bin")
LDLINUX_C32=$(find_syslinux_file ldlinux.c32 || echo "/usr/lib/syslinux/modules/bios/ldlinux.c32")
LIBUTIL_C32=$(find_syslinux_file libutil.c32 || echo "/usr/lib/syslinux/modules/bios/libutil.c32")
LIBCOM32_C32=$(find_syslinux_file libcom32.c32 || echo "/usr/lib/syslinux/modules/bios/libcom32.c32")
[ -f "$ISOLINUX_BIN" ] || { echo "[ERROR] isolinux.bin not found at $ISOLINUX_BIN (tried multiple paths)"; exit 1; }
cp "$ISOLINUX_BIN" $ISODIR/isolinux/
[ -f "$ISOHDPFX_BIN" ] && cp "$ISOHDPFX_BIN" $ISODIR/isolinux/ 2>/dev/null || true
[ -f "$LDLINUX_C32" ] && cp "$LDLINUX_C32" $ISODIR/isolinux/ || { echo "[WARN] ldlinux.c32 not found"; }
[ -f "$LIBUTIL_C32" ] && cp "$LIBUTIL_C32" $ISODIR/isolinux/ || true
[ -f "$LIBCOM32_C32" ] && cp "$LIBCOM32_C32" $ISODIR/isolinux/ || true
cat > $ISODIR/isolinux/isolinux.cfg <<'EOS_CFG'
DEFAULT lfsoc
TIMEOUT 30
PROMPT 0
SAY Booting LFSOC Installable Linux with opencode...
LABEL lfsoc
  MENU LABEL LFSOC Installable ^Linux with opencode
  KERNEL /boot/vmlinuz
  INITRD /boot/initramfs.cpio.gz
  APPEND root=/dev/ram0 console=tty0
EOS_CFG
xorriso -as mkisofs -o "$OUTPUT" -isohybrid-mbr "$ISOHDPFX_BIN" -c isolinux/boot.cat -b isolinux/isolinux.bin -no-emul-boot -boot-load-size 4 -boot-info-table $ISODIR 2>&1 | tail -n 2
ls -lh "$OUTPUT" | awk '{print "ISO:", $9, $5}'

echo "[7/7] QEMU boot + network test..."
cat > $WORKDIR/test.expect <<'EOS_EXPECT'
#!/usr/bin/expect -f
set timeout 150
set iso [lindex $argv 0]
spawn qemu-system-x86_64 -m 4096 -cpu max -cdrom $iso -nic user,model=virtio-net-pci -boot d -nographic -monitor none -no-reboot
expect {
  "root@lfsoc" { puts "\n=== BOOT OK ===" }
  timeout { puts "\n=== BOOT TIMEOUT ==="; exit 1 }
}
send "echo NETTEST; ip -4 addr show eth0 | grep inet; opencode --version\r"
expect "NETTEST"
expect "1.19." { puts "OPENCODE OK" }
send "poweroff -f\r"
expect eof
EOS_EXPECT
chmod +x $WORKDIR/test.expect
timeout 200 expect $WORKDIR/test.expect "$OUTPUT" 2>&1 | tee /tmp/lfsinstall_qemu.log | grep -E 'BOOT OK|OPENCODE OK|inet |BOOT TIMEOUT' || true

echo "Cleaning..."
rm -rf $WORKDIR
echo "Done: $OUTPUT"
echo "Manual: qemu-system-x86_64 -m 4096 -cpu max -cdrom $OUTPUT -hda disk.img -nic user,model=virtio-net-pci -boot d -nographic"
