# Qemu 開啟小 Linux by 自己寫的 `init`

```
@chinyakao ➜ ~/week0 $ tree
.
├── kernel
│   ├── boot
│   │   └── vmlinuz-6.8.0-163-generic
│   └── usr
│       └── share
│           └── doc
│               └── linux-image-6.8.0-163-generic
│                   ├── changelog.Debian.gz
│                   └── copyright
├── linux-image-6.8.0-163-generic_6.8.0-163.163_amd64.deb
├── riley-build-261230.cpio.gz
└── rootfs
    ├── bin
    │   └── busybox
    ├── dev
    ├── init
    ├── proc
    └── sys

12 directories, 7 files
```

## Prerequest
```
# install package
sudo apt update
sudo apt install -y qemu-system-x86 busybox-static cpio
# check version
qemu-system-x86_64 --version
ls -l /dev/kvm
# Download and extract kernel deb
apt download $(apt-cache depends linux-image-virtual | awk '/Depends: linux-image-[0-9]/{print $2}')
dpkg -x linux-image-6.8.0-163-generic_6.8.0-163.163_amd64.deb kernel
```

## 第一次開機
```
qemu-system-x86_64 \
-kernel kernel/boot/vmlinuz-6.8.0-163-generic \
-m 512 \
-nographic \
-append console=ttyS0
```

Kernel Panic 
因為 `VFS: Unable to mount root fs` 沒有給他可以執行的空間
```
[    3.158854] Kernel panic - not syncing: VFS: Unable to mount root fs on unknown-block(0,0)
[    3.160008] CPU: 0 PID: 1 Comm: swapper/0 Not tainted 6.8.0-163-generic #163-Ubuntu
[    3.160867] Hardware name: QEMU Ubuntu 24.04 PC v2 (i440FX + PIIX, arch_caps fix, 1996), BIOS 1.16.3-debian-1.4
[    3.162128] Call Trace:
[    3.163248]  <TASK>
[    3.163762]  dump_stack_lvl+0x27/0xa0
[    3.164410]  dump_stack+0x10/0x20
[    3.164636]  vpanic+0x308/0x360
[    3.164837]  panic+0x60/0x60
[    3.165125]  ? do_mount_root+0xd9/0x1f0
[    3.165470]  mount_root_generic+0x1a5/0x360
[    3.165886]  mount_root+0x98/0x100
[    3.166201]  ? __pfx_kernel_init+0x10/0x10
[    3.166583]  prepare_namespace+0x6c/0x2f0
[    3.166932]  kernel_init_freeable+0x1c6/0x210
[    3.167322]  kernel_init+0x1b/0x200
[    3.167713]  ret_from_fork+0x47/0x70
[    3.168100]  ? __pfx_kernel_init+0x10/0x10
[    3.168516]  ret_from_fork_asm+0x1b/0x30
[    3.169020]  </TASK>
[    3.170237] Kernel Offset: 0xa00000 from 0xffffffff81000000 (relocation range: 0xffffffff80000000-0xffffffffbf)
[    3.171251] ---[ end Kernel panic - not syncing: VFS: Unable to mount root fs on unknown-block(0,0) ]---
```
## 寫了 init 定義 mount 資料夾和給執行 shell 的檔案和空間
``` init
#! /bin/busybox sh

/bin/busybox mount -t proc proc /proc
/bin/busybox mount -t sysfs sysfs /sys
/bin/busybox mount -t devtmpfs devtmpfs /dev

exec /bin/busybox sh
```
在 rootfs 底下打包
```
if [ -d "./" ]
then
  echo "creating $2 from $1"
  (cd "./"; find . | cpio -o -H newc | gzip) > "../riley-build-261230.cpio.gz"
else
  echo "First argument must be a directory"
  exit 1
fi
```

## 第二次開機
```
qemu-system-x86_64 \
-kernel kernel/boot/vmlinuz-6.8.0-163-generic \
-m 512 \
-nographic \
-append console=ttyS0 \
-initrd riley-build-261230.cpio.gz
```

成功
```
[    3.426212] Freeing unused kernel image (rodata/data gap) memory: 1908K
[    3.727608] x86/mm: Checked W+X mappings: passed, no W+X pages found.
[    3.728933] Run /init as init process


BusyBox v1.36.1 (Ubuntu 1:1.36.1-6ubuntu3.1) built-in shell (ash)
Enter 'help' for a list of built-in commands.

sh: can't access tty; job control turned off
~ #
```

exit init shell 以後 kernel panic `Attempted to kill init!`
```
~ # exit
[    5.459262] Kernel panic - not syncing: Attempted to kill init! exitcode=0x00000000
[    5.460270] CPU: 0 PID: 1 Comm: busybox Not tainted 6.8.0-163-generic #163-Ubuntu
[    5.460761] Hardware name: QEMU Ubuntu 24.04 PC v2 (i440FX + PIIX, arch_caps fix, 1996), BIOS 1.16.3-debian-1.16.3-2 04/01/2014
[    5.461461] Call Trace:
[    5.462893]  <TASK>
[    5.464290]  dump_stack_lvl+0x27/0xa0
[    5.465804]  dump_stack+0x10/0x20
[    5.466591]  vpanic+0x308/0x360
[    5.466997]  panic+0x60/0x60
[    5.467194]  ? acct_update_integrals+0x61/0xa0
[    5.467431]  do_exit+0x513/0x530
[    5.467595]  ? do_syscall_64+0x94/0x180
[    5.468975]  do_group_exit+0x35/0x90
[    5.470008]  __x64_sys_exit_group+0x18/0x20
[    5.471055]  x64_sys_call+0x259b/0x25a0
[    5.471289]  do_syscall_64+0x87/0x180
[    5.471475]  ? update_load_avg+0x82/0x850
[    5.471687]  ? task_tick_fair+0x40/0x520
[    5.471876]  ? perf_event_task_tick+0x81/0xd0
[    5.472081]  ? scheduler_tick+0x158/0x390
[    5.472275]  ? update_process_times+0x8e/0xb0
[    5.472478]  ? tick_sched_handle+0x32/0x70
[    5.473001]  ? timerqueue_add+0xa6/0xd0
[    5.473639]  ? sysvec_apic_timer_interrupt+0xa6/0xd0
[    5.474276]  ? rseq_get_rseq_cs+0x22/0x280
[    5.474521]  ? rseq_ip_fixup+0x90/0x170
[    5.474787]  ? arch_exit_to_user_mode_prepare.isra.0+0x1a/0xe0
[    5.475086]  ? irqentry_exit_to_user_mode+0x38/0x1e0
[    5.475393]  ? irqentry_exit+0x43/0x50
[    5.475611]  entry_SYSCALL_64_after_hwframe+0x78/0x80
[    5.476162] RIP: 0033:0x4474cd
[    5.477015] Code: 66 2e 0f 1f 84 00 00 00 00 00 0f 1f 00 f3 0f 1e fa 48 c7 c6 e0 ff ff ff ba e7 00 00 00 eb 07 66 0f 1f 44 00 00 f4 89 d0 0f 05 <48> 3e
[    5.478302] RSP: 002b:00007ffdfebe3188 EFLAGS: 00000202 ORIG_RAX: 00000000000000e7
[    5.479880] RAX: ffffffffffffffda RBX: 0000000000000004 RCX: 00000000004474cd
[    5.480248] RDX: 00000000000000e7 RSI: ffffffffffffffe0 RDI: 0000000000000000
[    5.480621] RBP: 00007ffdfebe3280 R08: 00007ffdfebe3290 R09: 00007ffdfebe33b0
[    5.480956] R10: 0000000000000000 R11: 0000000000000202 R12: 0000000000000004
[    5.481270] R13: 00007ffdfebe34a8 R14: 00000000005fc848 R15: 0000000000000000
[    5.481708]  </TASK>
[    5.483128] Kernel Offset: 0x4e00000 from 0xffffffff81000000 (relocation range: 0xffffffff80000000-0xffffffffbfffffff)
[    5.486845] ---[ end Kernel panic - not syncing: Attempted to kill init! exitcode=0x00000000 ]---

```
## Question
1. 為什麼要在 QEMU 裡練習
2. /dev/kvm 為什麼 NO_PERMISSION
3. busybox 是什麼？
4. 為什麼要有 bin、proc、sys、dev？
5. 怎麼看是不是 statically linked？和 dynamic 差在哪？可以加上你答對的那題：為什麼只複製 /bin/ls 不能執行。
6. init 第一版寫錯的地方，例如 /bin/busybox/sh、proc 掛到 /
7. 最後一行為什麼是 exec /bin/busybox sh，不是 /bin/busybox exec sh？exec 做了什麼？
8. cpio -i 是打包嗎？和 -o、-t 差在哪？
9. zcat … | cpio -t 的功用是什麼？

