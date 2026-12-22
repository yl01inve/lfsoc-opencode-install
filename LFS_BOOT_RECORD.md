# LFS 簡單 Shell 開機測試記錄

**時間**: 2026-12-21 21:16 UTC
**ISO**: /mnt/disk3/work/21434/temp/w/lfsoc.iso (98M, 102760448 bytes)
**QEMU**: qemu-system-x86_64 -m 4096 -cpu max -cdrom lfsoc.iso -boot d -nographic -monitor none -no-reboot
**LFS 類型**: 極簡 LFS (僅進入 shell，無登入，無 systemd，BusyBox + Kernel 7.0.0-48 + opencode)

## 測試步驟
1. QEMU 載入 ISO via ISOLINUX
2. 等待 BIOS -> ISOLINUX -> 核心開機
3. 等待提示字 root@lfsoc:~#
4. 執行 uname -a, cat /etc/os-release, opencode --version, echo SUCCESS

## 結果
- BOOT SUCCESS - entered shell
- uname OK (Linux lfsoc 7.0.0-48-generic x86_64)
- os-release OK (LFSOC Minimal 1.0 LFS)
- opencode VERSION OK (1.19.6)
- FINAL SUCCESS MARKER (LFS_SIMPLE_SHELL_BOOT_SUCCESS)

## 結論
**成功**: ISO 可在 QEMU 純文字模式正常開機至 shell，無需安裝，直接運行，opencode 可用。

## 日誌片段
```
Booting LFSOC Minimal Linux with opencode...
Kernel: 7.0.0-48-generic Arch: x86_64
No login required - directly to shell
[OK] opencode found at /usr/local/bin/opencode
Dropping to shell
root@lfsoc:~# uname -a
Linux lfsoc 7.0.0-48-generic #48-Ubuntu SMP PREEMPT_DYNAMIC ... x86_64 GNU/Linux
root@lfsoc:~# opencode --version
1.19.6
root@lfsoc:~# echo LFS_SIMPLE_SHELL_BOOT_SUCCESS
LFS_SIMPLE_SHELL_BOOT_SUCCESS
```

## 失敗條件
- 1G RAM 會 Kernel panic deadlocked on memory -> 需 4G
- 缺 -cpu max 會 Illegal instruction (opencode 需 AVX2)
