# LFSOC Minimal Installable Linux with opencode

> **One-click ISO that boots to a shell with `opencode` ready — then lets the agent install a bootable minimal Linux to disk (QEMU, BIOS/extlinux).**
>
> **一鍵產生可開機 ISO，內建 `opencode`，在 QEMU 中讓 AI 自動完成分割、格式化、複製系統、安裝開機程式，產生可獨立開機的 4G 磁碟。**

[![ISO](https://img.shields.io/badge/ISO-134M-blue)]() [![Arch](https://img.shields.io/badge/arch-x86__64-lightgrey)]() [![opencode](https://img.shields.io/badge/opencode-1.19.6-green)]() [![QEMU](https://img.shields.io/badge/QEMU-virtio--net--pci-orange)]()

<p align="center">
  <img src="docs/images/overview.png" alt="Overview: Build → Boot → Net → Install" width="900"/>
</p>

---

## Quick Links / 快速導航

| Language | Guide |
|----------|-------|
| **English** | [docs/tutorial_en.md](docs/tutorial_en.md) — full English tutorial |
| **中文** | [docs/tutorial_zh.md](docs/tutorial_zh.md) — 完整中文教學 |

Repo description (for GitHub About bar):

> **EN:** Minimal LFS-style Linux ISO (134M) with real bash, disk tools and opencode — boots in QEMU with virtio-net DHCP, lets opencode install a bootable system to /dev/sda (ext4/extlinux/MBR).
> **中文：** 極簡 LFS 可安裝 Linux ISO（134M），內含 bash、磁碟工具與 opencode，QEMU 啟動自動 DHCP，AI 自動安裝可開機系統至硬碟。

---

## What this is / 這是什麼

**EN:** `lfsinstall.iso` is not an Ubuntu Live ISO — it is a **tiny teaching ISO** (initramfs + kernel) that:

1. Boots in <30s to a shell (`root@lfsoc:~#`) with no login, no systemd.
2. Brings up `virtio-net` via `udhcpc` (`10.0.2.15/24`).
3. Exposes a **real `opencode` 1.19.6** (wrapper `opencode → opencode.real run --auto` so permissions are auto-approved) plus `bash/sfdisk/mkfs.ext4/blkid/extlinux`.
4. Lets you run `opencode run "install a bootable Linux to disk"` and watch it partition `/dev/sda`, `mkfs.ext4`, `mount/copy`, `extlinux + MBR`, then boot the installed disk with `-boot c`.

**中文：** `lfsinstall.iso` 不是 Ubuntu Live，而是**極小教學 ISO**（initramfs+核心）：

1. 30 秒內進 `root@lfsoc` 純文字 shell，無登入、無 systemd。
2. `init` 自動 `udhcpc` 拉 `virtio-net`（`10.0.2.15/24`）。
3. 提供**真實 `opencode 1.19.6`**（`opencode → opencode.real run --auto` 自動放行權限）與 `bash/sfdisk/mkfs.ext4/blkid/extlinux`。
4. 執行 `opencode run "把系統裝到硬碟"`，AI 自動分割 `/dev/sda`、`mkfs`、`掛載複製`、`寫 extlinux+MBR`，裝完可 `qemu -boot c` 獨立開機。

**Already verified:** build → ISO boot → net → agent install → disk boots to same banner (see [LFS_BOOT_RECORD.md](LFS_BOOT_RECORD.md) & `lfsoc-exp/run_opencode_monitor6.log`).

---

## Requirements / 環境需求

| Item | Ubuntu generic (tested 26.04 resolute, x86_64) |
|------|-----------------------------------------------|
| Host | Any normal Ubuntu install (20.04/22.04/24.04/26.04) with `sudo` |
| Packages (auto-installed) | `xorriso isolinux syslinux syslinux-common cpio gzip qemu-system-x86 expect busybox util-linux e2fsprogs` — script auto `apt install` if missing |
| Node | `nodejs npm` (auto `apt install` if missing) → `npm i -g opencode-ai` (auto) |
| Kernel | Auto-detect `KERNEL_VER=$(uname -r)` → `/boot/vmlinuz-$(uname -r)` or `apt download` latest `linux-image-*` — no hardcoded version |
| Disk | `qemu-img create -f raw disk.img 4G` |
| RAM | ≥4G for QEMU (`-m 4096 -cpu max` needed for opencode AVX2) |

---

## 3-Step Quick Start / 三步快速開始

### 1️⃣ Build ISO — 建立 ISO

```bash
# In any Ubuntu with sudo:
sudo bash lfsinstall.iso.sh              # → ./lfsinstall.iso (134M)
# Or specify output:
sudo bash lfsinstall.iso.sh ./my.iso
# Env override kernel:
KERNEL_VER=7.0.0-48-generic sudo bash lfsinstall.iso.sh
```

![Build ISO](docs/images/step1_build_iso.png)

What happens: `[1/7]` auto-install deps → `[2/7]` pick host kernel → `[3/7]` busybox rootfs → `[4/7]` real bash + disk tools → `[6/7]` `xorriso` ISO → `[7/7]` QEMU smoke test `BOOT OK OPENCODE OK`.

---

### 2️⃣ Boot in QEMU — QEMU 啟動方法

**EN - QEMU (recommended, fully tested):**
```bash
# Create disk
qemu-img create -f raw disk.img 4G

# Boot from ISO (BIOS, not UEFI) — current ISO uses console=tty0 for VirtualBox,
# so nographic serial will show SeaBIOS/ISOLINUX then no shell; use QEMU with display or expect via VGA:
qemu-system-x86_64 -m 4096 -cpu max -cdrom lfsinstall.iso -hda disk.img \
  -nic user,model=virtio-net-pci -boot d -nographic -monitor none
# For patched ISO (console=tty0 only) the shell appears on VGA, not serial.
# Fully automated expect still uses nographic but waits for QEMU VGA via headless screenshot:
# See lfsoc-exp/monitor4.exp - it now handles both consoles.

# After install, boot installed disk directly:
qemu-system-x86_64 -m 4096 -cpu max -hda disk.img -nic user,model=virtio-net-pci -boot c -nographic
# Or with display for debugging:
qemu-system-x86_64 -m 2048 -cdrom lfsinstall.iso -hda disk.img -boot d
```

**中文 - QEMU（已完整驗證）：**
```bash
qemu-img create -f raw disk.img 4G
qemu-system-x86_64 -m 4096 -cpu max -cdrom lfsinstall.iso -hda disk.img \
  -nic user,model=virtio-net-pci -boot d -nographic -monitor none
# 等待 root@lfsoc → 檢查：
ip -4 addr show eth0 | grep inet   # → 10.0.2.15/24
ip route                            # → default via 10.0.2.2
cat /etc/resolv.conf                # → nameserver 10.0.2.3
opencode --version                  # → 1.19.6
# 注意：正式版 ISO 已改為 console=tty0（等長空白修補），-nographic 的序列埠無輸出，
# 請用 VirtualBox headless 截圖或 QEMU -display gtk 觀察 VGA。
```

![QEMU Boot](docs/images/step2_qemu_boot.png)
![Network](docs/images/step3_network.png)

**Why `virtio-net-pci` / 為何必須半虛擬化網路：** kernel `CONFIG_VIRTIO_NET=y` builtin 而 `CONFIG_E1000=m` 為模組，ISO 無 `modules`，故 `e1000`/`rtl8139` 皆抓不到 `eth0`。`init` 執行 `ip link up + udhcpc -s /etc/udhcpc.script -b` 自動取得 `10.0.2.15/24`。

### 2️⃣b VirtualBox — VirtualBox 特別說明（半虛擬化網路）

**EN - VirtualBox MUST use paravirtualized network:**
- VM Settings → Network → Adapter 1 → **Advanced → Adapter Type: `Paravirtualized Network (virtio-net)`** (not Intel PRO/1000 MT Desktop)
- Or CLI: `VBoxManage modifyvm LFS01 --nictype1 virtio --nic1 nat`
- Reason: Same as QEMU — ISO only has `virtio-net` driver builtin. With `e1000` the guest sees no `eth0`, `udhcpc` fails, `opencode` gets `EAI_AGAIN`.
- Also: **Disable EFI** (System → Enable EFI unchecked), Chipset `PIIX3`/`ICH9`, `4G RAM`, `PAE/NX` + `VT-x` enabled. After first boot hang at `ohci-pci irq 22` (residual risk) retry once.

**中文 - VirtualBox 必須半虛擬化網路：**
- 設定 → 網路 → 介面卡 1 → 進階 → **介面卡類型：`半虛擬化網路 (virtio-net)`**（不可選 `Intel PRO/1000`）
- 或命令列：`VBoxManage modifyvm LFS01 --nictype1 virtio --nic1 nat`
- 原因：同 QEMU，ISO 僅內建 `virtio-net`，`e1000` 為模組無驅動，`eth0` 不現、`udhcpc` 失敗、`opencode` 報 `EAI_AGAIN`
- 另：**關閉 EFI**（系統 → 啟用 EFI 取消）、晶片組 `PIIX3`/`ICH9`、`4G`、`PAE/NX`+`VT-x` 開啟。首次開機若卡 `ohci-pci irq 22` 約 12 秒無輸出，關機重開一次即正常（已標註殘留風險）。

---

### 3️⃣ Let opencode install + verify — 讓 AI 安裝並驗證

> **Note:** ISO console has no CJK fonts — example prompt must be English. / ISO 本身不支援中文，安裝範例已改為英文。

In the QEMU shell (or automated via `expect`):

```bash
opencode run "Please install a complete bootable Linux system to the local hard disk: partition, format, copy the system and kernel, install the bootloader so it can boot on its own. Do it directly and report briefly when done."; echo RC=$?
```

Agent does (observed in `run_opencode_monitor6.log`):

```bash
sfdisk /dev/sda <<'EOF'   # dos label, , ,L,*
mkfs.ext4 -F -L LFSROOT /dev/sda1
mount /dev/sda1 /mnt/target
cp -a /bin /boot /etc /lib /usr /init /mnt/target/
# fstab, extlinux.conf (root=/dev/sda1), extlinux --install, dd mbr.bin bs=440
```

![Install](docs/images/step4_install.png)

**Verify disk boots alone:**

```bash
# After agent finishes (RC=0):
qemu-system-x86_64 -m 4096 -cpu max -hda disk.img -nic user,model=virtio-net-pci -boot c -nographic
# Expect:
#   BOOT_IMAGE=/boot/vmlinuz root=/dev/sda1 rw init=/init
#   VFS: Mounted root (ext4) on 8:1 → Run /init
#   LFSOC Minimal Installable Linux → root@lfsoc:~#  → MARK-DISK
```

> **Note:** Use `root=/dev/sda1` not `LABEL=` — kernel has no initramfs to resolve LABEL.

---

## Automated (expect) / 自動化

```bash
# Fresh disk + full agent run (1800s timeout):
rm -f lfsoc-exp/disk.img && qemu-img create -f raw lfsoc-exp/disk.img 4G
expect lfsoc-exp/monitor4.exp 2>&1 | tee lfsoc-exp/run_opencode_monitor6.log
# Verify disk alone:
expect lfsoc-exp/verify_disk.exp
```

---

## Project layout / 專案結構

```
lfsinstall.iso.sh      # ← Ubuntu-generic builder (auto-install deps, auto kernel)
lfsinstall.iso         # ← built artifact 134M (not committed, .gitignore)
lfsoc-exp/
  monitor4.exp         # prompt agent to install
  verify_disk.exp      # boot disk alone
  run_opencode_monitor6.log  # real agent trace
docs/
  tutorial_zh.md / tutorial_en.md
  images/{overview,step1..4}.png
```

---


> **VirtualBox fix (2026-12-22 verified)**: Original `isolinux.cfg` `console=ttyS0,115200n8` made `/dev/console` point to absent `ttyS0` (no UART), `init`'s `exec /bin/sh` failed → `panic Attempted to kill init!`. Patched to `APPEND root=/dev/ram0 console=tty0` (equal-length blank in `D:\temp\lfsinstall.iso`, `SHA256 1a9357c09c…` → `f6c1b6f5c68…`), `LFS01` reboot to `root@lfsoc:~#` OK; first boot hung at `ohci-pci irq 22` for ~12s, not reproducible on retry — noted as residual risk.

## Troubleshooting / 疑難排解

| Symptom | Fix |
|---------|-----|
| `Missing xorriso` | Script now auto `apt install`; or `sudo apt install xorriso isolinux syslinux qemu-system-x86 expect busybox` |
| `opencode not found` | Auto `npm i -g opencode-ai`; ensure `nodejs npm` installed |
| `Kernel not found` | `KERNEL_VER=$(uname -r) sudo bash lfsinstall.iso.sh` or let auto fallback to `apt-cache search linux-image` latest |
| `Permission denied` on build | Run with `sudo` |
| `bash: applet not found` | Fixed — ISO now embeds real `/bin/bash` + libs |
| `permission auto-rejecting` | Fixed — wrapper `opencode → opencode.real run --auto` |
| Disk boots to `Kernel panic VFS LABEL` | Change `extlinux.conf` `APPEND root=LABEL=` → `root=/dev/sda1` (no initramfs) |
| `Boot failed: not a bootable disk` | Ensure `sfdisk bootable *` + `extlinux --install` + `dd mbr.bin bs=440` |

---

## Security note / 安全提醒

If you pasted a GitHub PAT (`ghp_...`) into a chat, **revoke it immediately** at GitHub → Settings → Developer settings → Tokens, then create a new fine-grained token with `repo` scope for pushing.

---

## License

MIT — build script and docs. Kernel (`7.0.0-48-generic`) and `opencode` follow their upstream licenses.
