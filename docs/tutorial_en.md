# LFSOC Minimal Installable System — Complete English Tutorial

> From scratch: **Build ISO → Install QEMU → Configure Network → Install Base System**, fully automated by `opencode` inside QEMU.

![Overview](images/overview.png)

---

## Contents

1. [Prerequisites](#1-prerequisites)
2. [Step 1: Build ISO](#2-step-1-build-iso-lfsinstallisosh)
3. [Step 2: Boot with QEMU](#3-step-2-boot-with-qemu)
4. [Step 3: Network (automatic)](#4-step-3-network-automatic)
5. [Step 4: Install Base System to Disk](#5-step-4-install-base-system-to-disk)
6. [Verify: Disk boots alone](#6-verify-disk-boots-alone)
7. [Automation](#7-automation)
8. [FAQ](#8-faq)

---

## 1. Prerequisites

**Recommended:** Any normal Ubuntu install (20.04 / 22.04 / 24.04 / 26.04, `x86_64`, with `sudo`).

`lfsinstall.iso.sh` is now Ubuntu-generic:

- Auto-detects package manager (`apt/dnf/yum/pacman/apk`), auto installs `xorriso/cpio/gzip/qemu-system-x86/expect/busybox/util-linux/e2fsprogs/syslinux/isolinux` if missing
- Auto installs `opencode`: `npm i -g opencode-ai` (installs `nodejs/npm` first if needed)
- Kernel: `KERNEL_VER="${KERNEL_VER:-$(uname -r)}"` prefers host `/boot/vmlinuz-$(uname -r)`, falls back to `apt` search for latest `linux-image-*` (so no hardcoded `7.0.0-48-generic` needed)

Bare metal or VM works, no physical CD needed.

```bash
lsb_release -a
uname -r
qemu-system-x86_64 --version || echo "to be installed"
```

---

## 2. Step 1: Build ISO (`lfsinstall.iso.sh`)

```bash
git clone <your-repo> && cd <repo>
sudo bash lfsinstall.iso.sh
# Custom output:
sudo bash lfsinstall.iso.sh ./my-lfs.iso
# Pin kernel:
KERNEL_VER=7.0.0-48-generic sudo bash lfsinstall.iso.sh
```

![Step 1 Build ISO](images/step1_build_iso.png)

**Internals (7 stages):**

1. `[1/7]` check & auto-install deps
2. `[2/7]` prepare kernel (`17M`, host kernel or apt)
3. `[3/7]` busybox rootfs (`proc/sys/dev`, no systemd)
4. `[4/7]` add real `bash` + disk tools (`sfdisk/fdisk/lsblk/blkid/mkfs.ext4/mke2fs/extlinux` + `.so`)
5. `[5/7]` write `init` (with DHCP hook), `passwd/hostname`
6. `[6/7]` `cpio|gzip` → `initramfs.cpio.gz` + `xorriso` → `lfsinstall.iso` (`134M`)
7. `[7/7]` QEMU smoke: `BOOT OK` + `OPENCODE OK`

**Artifacts:** `lfsinstall.iso` (`isolinux`, `isohybrid-mbr` so dd-able to USB)

---

## 3. Step 2: Boot with QEMU

### 3.1 Install QEMU if needed

```bash
sudo apt update && sudo apt install -y qemu-system-x86 qemu-utils
```

### 3.2 Create empty disk

```bash
qemu-img create -f raw disk.img 4G
```

### 3.3 Boot from ISO

```bash
qemu-system-x86_64 -m 4096 -cpu max \
  -cdrom lfsinstall.iso -hda disk.img \
  -nic user,model=virtio-net-pci \
  -boot d -nographic -monitor none
```

![Step 2 QEMU Boot](images/step2_qemu_boot.png)

**Flags explained:**

- `-m 4096`: opencode needs 4G, 1G panics
- `-cpu max`: opencode binary needs AVX2
- `-nic user,model=virtio-net-pci`: kernel only has `CONFIG_VIRTIO_NET=y` builtin; default `e1000` is a module and ISO has no modules
- `-boot d` → `c` after install

**Boot flow:** `SeaBIOS → ISOLINUX → Loading vmlinuz/initramfs → Run /init → [NET] → banner → Toolchain check → root@lfsoc`

---

## 4. Step 3: Network (automatic)

`init` already does:

```sh
IFACE=$(ls /sys/class/net | grep -v lo | head -1)  # eth0
ip link set $IFACE up
udhcpc -i $IFACE -s /etc/udhcpc.script -b -t 5 -T 3
# bound → ip addr add / ip route + /etc/resolv.conf
```

![Step 3 Network](images/step3_network.png)

**Verify:**

```bash
ip -4 addr show eth0 | grep inet   # inet 10.0.2.15/24
ip route                            # default via 10.0.2.2
cat /etc/resolv.conf                # nameserver 10.0.2.3
opencode --version                  # 1.19.6
```


### 3.1 VirtualBox paravirtualized network (required)

- VirtualBox GUI: Settings → Network → Adapter1 → Advanced → **Adapter Type: Paravirtualized Network (virtio-net)**
- CLI: `VBoxManage modifyvm LFS01 --nictype1 virtio --nic1 nat --cableconnected1 on`
- Same reason as QEMU — only `virtio-net` builtin, `e1000` is a module
- Disable EFI, PIIX3/ICH9, 4G, PAE/NX+VT-x on; if first boot hangs at `ohci-pci irq 22`, poweroff and retry

No manual steps; if it fails, ensure `-nic user,model=virtio-net-pci` is present.

---

## 5. Step 4: Install Base System to Disk

At `root@lfsoc` prompt:

```bash
opencode run "Please install a bootable Linux system to the local disk: partition, format, copy the system and kernel, install the bootloader so it can boot on its own. Do it directly and report briefly when done."; echo RC=$?
```

![Step 4 Install](images/step4_install.png)

**What the agent actually ran (from `run_opencode_monitor6.log`):**

```bash
sfdisk /dev/sda <<'EOF'
label: dos
, ,L,*
EOF
# → /dev/sda1 * 2048 8388607 4G 83 Linux

mkfs.ext4 -F -L LFSROOT /dev/sda1
mount /dev/sda1 /mnt/target

cp -a /bin /boot /etc /lib /lib64 /sbin /usr /var /root /init /mnt/target/
mkdir -p /mnt/target/{dev,proc,sys,run,tmp,mnt}

cat > /mnt/target/etc/fstab <<'FSTAB'
LABEL=LFSROOT / ext4 defaults 0 1
...

mkdir -p /mnt/target/boot/extlinux
cp /usr/lib/syslinux/modules/bios/ldlinux.c32 /mnt/target/boot/extlinux/
cat > /mnt/target/boot/extlinux/extlinux.conf <<'CONF'
DEFAULT lfsoc
  KERNEL /boot/vmlinuz
  APPEND root=/dev/sda1 rw init=/init console=tty0 console=ttyS0,115200
CONF

extlinux --install /mnt/target/boot/extlinux
dd if=/usr/lib/syslinux/mbr/mbr.bin of=/dev/sda bs=440 count=1 conv=notrunc
# → BOOT_INSTALLED
umount /mnt/target
```

**Key:** Use `root=/dev/sda1` not `LABEL=` because there is no initramfs to resolve labels.

---

## 6. Verify: Disk boots alone

```bash
qemu-system-x86_64 -m 4096 -cpu max -hda disk.img \
  -nic user,model=virtio-net-pci -boot c -nographic
```

Expected:

```
BOOT_IMAGE=/boot/vmlinuz root=/dev/sda1 rw init=/init
VFS: Mounted root (ext4) on 8:1 → Run /init
[NET] eth0 addr=10.0.2.15/24 ...
LFSOC Minimal Installable Linux
=== Toolchain check ===
[OK] bash ... [OK] extlinux
root@lfsoc:~# echo MARK-DISK
```

Automated:

```bash
expect lfsoc-exp/verify_disk.exp
# → DISK BOOT: BANNER → Toolchain → MARK-DISK
```

---

## 7. Automation

```bash
rm -f lfsoc-exp/disk.img && qemu-img create -f raw lfsoc-exp/disk.img 4G
timeout 1900 expect lfsoc-exp/monitor4.exp 2>&1 | tee lfsoc-exp/run.log
timeout 120 expect lfsoc-exp/verify_disk.exp
```

`monitor4.exp`: wait `root@lfsoc` → `send opencode run "..."` → wait return → `poweroff -f`.

---

## 8. FAQ

| Symptom | Cause | Fix |
|---------|-------|-----|
| `Kernel panic VFS LABEL` | `extlinux.conf` uses `LABEL=` | Change to `root=/dev/sda1 rw init=/init` |
| `bash: applet not found` | Old ISO without real bash | Use new `lfsinstall.iso` |
| `permission auto-rejecting` | opencode permissions | Fixed wrapper `run --auto` |
| `Boot failed: not a bootable` | Missing MBR/bootable | Ensure `sfdisk *,bootable` + `extlinux --install` + `dd mbr.bin` |
| `getaddrinfo EAI_AGAIN` | No network | Use `-nic user,model=virtio-net-pci` |
| Build `Missing xorriso` | Missing pkg | Now auto `apt install`; or `sudo apt install xorriso isolinux syslinux qemu-system-x86 expect` |

---

## References

- Build log: `LFS_BOOT_RECORD.md`
- Real traces: `lfsoc-exp/run_opencode_monitor6.log` (also `4/5`)
- Kernel builtins: `CONFIG_EXT4_FS=y CONFIG_VIRTIO_NET=y CONFIG_VIRTIO_BLK=y` (no modules, `iso9660` not builtin → need `root=/dev/sda1`)

