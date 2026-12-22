# LFSOC 極簡可安裝系統 — 完整中文教學

> 從零開始：**建立 ISO → 安裝 QEMU → 設定網路 → 安裝基本系統**，全程在 QEMU 中由 `opencode` 自動完成。

![Overview](images/overview.png)

---

## 目錄

1. [環境準備](#1-環境準備)
2. [步驟 1：建立 ISO](#2-步驟-1建立-iso-lfsinstallisoshaut)
3. [步驟 2：用 QEMU 開機](#3-步驟-2用-qemu-開機)
4. [步驟 3：網路設定（自動完成）](#4-步驟-3網路設定自動完成)
5. [步驟 4：安裝基本系統到硬碟](#5-步驟-4安裝基本系統到硬碟)
6. [驗證：硬碟獨立開機](#6-驗證硬碟獨立開機)
7. [自動化腳本](#7-自動化腳本)
8. [常見問題](#8-常見問題)

---

## 1. 環境準備

**建議：** 任意 Ubuntu 常態安裝（20.04 / 22.04 / 24.04 / 26.04，`x86_64`，有 `sudo`）。

`lfsinstall.iso.sh` 已做到自動處理依賴與核心：

- 自動偵測套件管理器（`apt/dnf/yum/pacman/apk`），缺 `xorriso/cpio/gzip/qemu-system-x86/expect/busybox/util-linux/e2fsprogs/syslinux/isolinux` 即 `apt install`
- 自動安裝 `opencode`：`npm i -g opencode-ai`（缺 `nodejs/npm` 則先裝）
- 核心：`KERNEL_VER="${KERNEL_VER:-$(uname -r)}"` 優先用本機 `/boot/vmlinuz-$(uname -r)`，無則從 `apt` 搜最新 `linux-image-*`（如 `7.0.0-48-generic`）

實體機或雲端 VM 皆可，無需實體光碟。

```bash
# 檢查版本
lsb_release -a
uname -r
qemu-system-x86_64 --version || echo "待安裝"
```

---

## 2. 步驟 1：建立 ISO (`lfsinstall.iso.sh`)

```bash
git clone <your-repo> && cd <repo>
# 或直接使用現有 lfsinstall.iso.sh
sudo bash lfsinstall.iso.sh
# 指定輸出：
sudo bash lfsinstall.iso.sh ./my-lfs.iso
# 指定核心（可選）：
KERNEL_VER=7.0.0-48-generic sudo bash lfsinstall.iso.sh
```

![Step 1 Build ISO](images/step1_build_iso.png)

**內部流程（7 步）：**

1. `[1/7]` 檢查並自動安裝依賴
2. `[2/7]` 準備核心（本機核心或 apt 下載，`17M`）
3. `[3/7]` 以 BusyBox 搭建極簡 rootfs（`proc/sys/dev`，無 systemd）
4. `[4/7]` 加入真實 `bash` 與磁碟工具（`sfdisk/fdisk/lsblk/blkid/mkfs.ext4/mke2fs/extlinux`，含 `.so` 依賴）
5. `[5/7]` 寫入 `init`（含網路腳本）、`passwd/hostname/os-release`
6. `[6/7]` `cpio | gzip` → `initramfs.cpio.gz` + `xorriso -as mkisofs` 生成 `lfsinstall.iso`（`134M`）
7. `[7/7]` QEMU 煙霧測試：`BOOT OK` + `OPENCODE OK`

**產物：**

- `lfsinstall.iso`（`isolinux` 引導，`isohybrid-mbr` 可寫 U 盤）
- `WORKDIR/rootfs` 展示可在本機檢視（構建完自動清理）

---

## 3. 步驟 2：用 QEMU 開機

### 3.1 安裝 QEMU（如未安裝）

```bash
sudo apt update && sudo apt install -y qemu-system-x86 qemu-utils
qemu-img --version
```

### 3.2 建立空白硬碟

```bash
qemu-img create -f raw disk.img 4G
ls -lh disk.img  # 4.0G
fdisk -l disk.img  # 尚無分割表
```

### 3.3 從 ISO 開機

```bash
qemu-system-x86_64 -m 4096 -cpu max \
  -cdrom lfsinstall.iso -hda disk.img \
  -nic user,model=virtio-net-pci \
  -boot d -nographic -monitor none
```

![Step 2 QEMU Boot](images/step2_qemu_boot.png)

**關鍵參數：**

- `-m 4096`：`opencode` 需 4G，`1G` 會 panic
- `-cpu max`：`opencode` 二進位需 AVX2，否則 Illegal instruction
- `-nic user,model=virtio-net-pci`：核心僅 `CONFIG_VIRTIO_NET=y` 內建，預設 `e1000` 為模組無法驅動
- `-boot d`：從光碟啟動；裝完改 `-boot c` 從硬碟

**啟動過程：**

`SeaBIOS → ISOLINUX → Loading vmlinuz/initramfs → Run /init → [NET] eth0 ... → LFSOC banner → Toolchain check → root@lfsoc`

---

## 4. 步驟 3：網路設定（自動完成）

`lfsinstall.iso.sh` 已在 `init` 內建：

```sh
IFACE=$(ls /sys/class/net | grep -v lo | head -1)  # eth0 (virtio-net)
ip link set $IFACE up
udhcpc -i $IFACE -s /etc/udhcpc.script -b -t 5 -T 3
# /etc/udhcpc.script: bound → ip addr add / ip route + /etc/resolv.conf
```

![Step 3 Network](images/step3_network.png)

**驗證：**

```bash
ip -4 addr show eth0 | grep inet
# inet 10.0.2.15/24 scope global eth0
ip route
# default via 10.0.2.2 dev eth0
cat /etc/resolv.conf
# nameserver 10.0.2.3
ping -c1 10.0.2.3
opencode --version
# 1.19.6
```


### 3.1 VirtualBox 半虛擬化網路（必選）

- VirtualBox 介面：設定 → 網路 → 介面卡1 → 進階 → 介面卡類型選 **`半虛擬化網路 (virtio-net)`**（非 Intel PRO/1000）
- CLI：`VBoxManage modifyvm LFS01 --nictype1 virtio --nic1 nat --cableconnected1 on`
- 原因同 QEMU，ISO 僅 `CONFIG_VIRTIO_NET=y` 內建，`e1000` 抓不到 `eth0`
- 關 EFI、PIIX3/ICH9、4G、PAE/NX+VT-x 開啟；首次卡 `ohci-pci irq 22` 重開一次

無需手動；若失敗，檢查 QEMU 是否帶 `-nic user,model=virtio-net-pci`。

---

## 5. 步驟 4：安裝基本系統到硬碟

在 `root@lfsoc` shell 中直接下：

```bash
opencode run "Please install a complete bootable Linux system to the local hard disk: partition, format, copy the system and kernel, install the bootloader so it can boot on its own. Do it directly and report briefly when done."; echo RC=$?
```

![Step 4 Install](images/step4_install.png)

**AI 實際執行的操作（截取自 `run_opencode_monitor6.log`）：**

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
proc  /proc proc defaults 0 0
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
umount /mnt/target; echo RC=0
```

**要點：**

- 必須用 `root=/dev/sda1` 而非 `LABEL=`，因無 initramfs 解析 LABEL
- `extlinux` 需 `ldlinux.c32/libutil.c32`，`mbr.bin` 寫前 440 位元組

---

## 6. 驗證：硬碟獨立開機

```bash
# 關閉舊 QEMU 後
qemu-system-x86_64 -m 4096 -cpu max -hda disk.img \
  -nic user,model=virtio-net-pci -boot c -nographic
```

預期：

```
BOOT_IMAGE=/boot/vmlinuz root=/dev/sda1 rw init=/init
VFS: Mounted root (ext4 filesystem) on device 8:1
Run /init as init process
[NET] eth0 addr=10.0.2.15/24 ...
LFSOC Minimal Installable Linux
=== Toolchain check ===
[OK] bash ... [OK] extlinux
root@lfsoc:~# echo MARK-DISK → MARK-DISK
```

自動化驗證：

```bash
expect lfsoc-exp/verify_disk.exp
# → DISK BOOT: BANNER → Toolchain check → MARK-DISK
```

---

## 7. 自動化腳本

```bash
# 一鍵從零到安裝（需 expect）
rm -f lfsoc-exp/disk.img && qemu-img create -f raw lfsoc-exp/disk.img 4G
timeout 1900 expect lfsoc-exp/monitor4.exp 2>&1 | tee lfsoc-exp/run.log
# 檢查日誌：grep BOOT_INSTALLED lfsoc-exp/run.log

# 驗證硬碟
timeout 120 expect lfsoc-exp/verify_disk.exp
```

`monitor4.exp` 內容：等待 `root@lfsoc` → `send opencode run "..."; echo RC=$?` → 等 `root@lfsoc` 返回 → `poweroff -f`。

---

## 8. 常見問題

| 問題 | 原因 | 解法 |
|------|------|------|
| `Kernel panic VFS LABEL` | `extlinux.conf` 用 `LABEL=` | 改 `root=/dev/sda1 rw init=/init` |
| `bash: applet not found` | 舊 ISO 無真實 bash | 用新 `lfsinstall.iso`（已含 `/bin/bash`） |
| `permission auto-rejecting` | `opencode` 權限 | 已改 wrapper `run --auto`，勿手動擋 |
| `Boot failed: not a bootable` | 未寫 MBR/bootable | 確保 `sfdisk *, bootable` + `extlinux --install` + `dd mbr.bin` |
| `getaddrinfo EAI_AGAIN` | 無網路 | 確保 `-nic user,model=virtio-net-pci`，舊 `-net none` 移除 |
| 構建時 `Missing xorriso` | 環境缺套件 | 腳本已自動 `apt install`，或手動 `sudo apt install xorriso isolinux syslinux qemu-system-x86 expect` |

---

## 參考

- 構建記錄：`LFS_BOOT_RECORD.md`
- 實測日誌：`lfsoc-exp/run_opencode_monitor6.log`（成功版 `run_opencode_monitor4/5.log`）
- 核心內建：`CONFIG_EXT4_FS=y CONFIG_VIRTIO_NET=y CONFIG_VIRTIO_BLK=y`（無模組，`iso9660` 非內建，故裝完用 `root=/dev/sda1`）

