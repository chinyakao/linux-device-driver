再看一次這版

# QEMU 開啟小 Linux by 自己寫的 `init`

## Prerequisites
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
- `-kernel`: 要開哪個 kernel 檔案
- `-m 512`: 記憶體大小 (MB)
- `-nographic`: 不開視窗, 改用終端機
- `-append "..."`: 傳給 kernel 的參數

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

**它為什麼 panic:** 往上找, 應該有一行類似 `VFS: Unable to mount root fs`

kernel 已經跑起來了, 但找不到根檔案系統, 也就沒有第一個程式 (PID 1) 可以執行

<img width="1094" height="961" alt="第一次開機的 kernel panic" src="https://github.com/user-attachments/assets/404d81a9-43af-459f-98a0-c168d5463b39" />

## 做一個最小的 initramfs, 開機進入 shell

initramfs 是一包檔案, kernel 開機時會把它解到記憶體, 再執行裡面的 `/init`

**完成標準:** 出現 shell 提示符號, 並且 `busybox uname -r` 印出 `6.8.0-163-generic`

### 1. 在 `~/week0` 建一個 `rootfs` 資料夾, 裡面要有 `bin`, `proc`, `sys`, `dev`
```
...
└── rootfs
    ├── bin
    ├── dev
    ├── proc
    └── sys
```

**為什麼要這四個資料夾?**

- `bin`: 放執行檔, e.g., `busybox`
- `proc`: 顯示行程和 kernel 狀態, `ps`, `lsmod` 會讀這裡
- `sys`: 顯示裝置, driver 和 module, e.g., `/sys/module`
- `dev`: 裝置檔案, 例如序列埠 `/dev/ttyS0`

`bin` 裡是真的檔案. 另外三個一開始是空的, 只是掛載點, 內容由 kernel 在 `mount` 之後即時產生, 所以資料夾要先存在

### 2. 把 `busybox` 複製到 `rootfs/bin`, 用 `which busybox` 找位置, 再用 `file` 確認它是 statically linked
```
...
└── rootfs
    ├── bin
    │   └── busybox
    ├── dev
    ├── proc
    └── sys
```

**busybox 是什麼?**

它把 `sh`, `ls`, `mount`, `cat` 等很多常用指令的精簡版, 全部裝進一個執行檔. 虛擬機裡目前什麼都沒有, 連 `ls` 都沒有, 所以放這一個檔案就有整套基本工具. 用法是 `busybox ls`, `busybox mount`

**static 和 dynamic 差在哪?**

程式會用到共用的函式庫, 例如 libc 提供的 `printf`
- **dynamic**: 程式裡沒有函式庫, 執行時才去系統找 `.so` 檔. 檔案小, 但換到沒有那些 `.so` 的地方就跑不起來
- **static**: 需要的函式庫都包在執行檔裡, 單獨一個檔案就能跑
- `file` 會直接寫出 `statically linked` 或 `dynamically linked`, e.g., `file -L $(which busybox)`, `file -L /bin/ls`
- `ldd` 會列出需要哪些 `.so`, e.g., `ldd $(which busybox)`, `ldd /bin/ls`
- 如果只把 `/bin/ls` 複製到 `rootfs/bin`, 在虛擬機裡能執行嗎? 為什麼?
  - *Ans:* 不行, 因為這樣 QEMU 開機時找不到 dynamic 的 `.so` 檔, 無法執行. 這時的錯誤訊息常常是 `ls: not found`, 看起來像檔案不存在, 其實缺的是負責載入 `.so` 的程式 `ld-linux`, 它本身也沒被放進去

### 3. 自己寫 `rootfs/init`, 這是一個 shell script, 要做三件事

```sh
#! /bin/busybox sh

/bin/busybox mount -t proc proc /proc
/bin/busybox mount -t sysfs sysfs /sys
/bin/busybox mount -t devtmpfs devtmpfs /dev

exec /bin/busybox sh
```

1. 第一行指定用哪個 shell 執行. Note: 虛擬機裡只有自己放進去的檔案
   - 我自己第一版寫錯成 `/bin/busybox/sh`, 這樣的意思是"`busybox` 資料夾裡的 `sh`"
   - 但 `busybox` 是一個檔案, `sh` 應該是傳給它的參數
   - 可以參考 Python 腳本常見的寫法 `#!/usr/bin/env python3`, 看它怎麼分開"程式"和"參數"
2. 掛載 `proc`, `sysfs`, `devtmpfs`
   - `-t 類型` 後面要有兩個東西, 先是名稱, 再是掛載點
   - 以另一種檔案系統為例: `mount -t tmpfs tmpfs /tmp`, 第一個 `tmpfs` 是類型, 第二個是名稱. 這類檔案系統沒有對應的硬碟, 所以名稱通常直接寫成和類型一樣
3. 最後啟動一個 shell, 而且 `/init` 不能結束, 因為 PID 1 一結束, kernel 就會再 panic
   - `exec /bin/busybox sh`: `exec 完整的指令`, 意思是"目前的 shell, 請把自己換成後面這個程式"

**為什麼要用 `exec`?**
- 不加 `exec`: `/init` (PID 1) 另外開一個子行程跑 shell, 自己在旁邊等. shell 一離開, 腳本就跑完, PID 1 也跟著結束
- 加 `exec`: 不開新行程, PID 1 直接變成那個 shell, PID 還是 1

所以兩種寫法其實都能進到 shell, 但加 `exec` 少一個多餘的行程, shell 自己就是 PID 1. 不過兩種情況下, 在 shell 裡打 `exit` 都會讓 PID 1 結束, 造成 kernel panic. 這是正常的, 開機成功後可以故意試一次

**開機時依序發生的事:**
1. kernel 執行 `/init`, 它成為 PID 1
2. kernel 看到第一行 `#! /bin/busybox sh`, 所以 PID 1 實際上是一個 busybox shell, 正在逐行讀此的腳本
3. 這個 shell 執行三行 `mount`. 每一行都會開一個子行程, 做完就結束, 再回到 PID 1
4. 讀到 `exec /bin/busybox sh`, PID 1 不開子行程, 而是把自己換成一個新的 shell. 新的 shell 沒有腳本要讀, 所以會等從鍵盤輸入

### 4. 給 `init` 執行權限, 再打包成 `.cpio.gz`

做法在 [kernel 的 initramfs 文件](https://docs.kernel.org/filesystems/ramfs-rootfs-initramfs.html), 搜尋 `newc`

在 `rootfs` 底下打包

Note: `init` 要有執行權限, `chmod +x init`
```
find . | cpio -o -H newc | gzip > "../riley-build-261230.cpio.gz"
```

### 5. 在剛才的 QEMU 指令加上 `-initrd`, 指向打包好的檔案
```
qemu-system-x86_64 \
-kernel kernel/boot/vmlinuz-6.8.0-163-generic \
-m 512 \
-nographic \
-append console=ttyS0 \
-initrd riley-build-261230.cpio.gz
```

## 第二次開機成功
```
[    3.426212] Freeing unused kernel image (rodata/data gap) memory: 1908K
[    3.727608] x86/mm: Checked W+X mappings: passed, no W+X pages found.
[    3.728933] Run /init as init process


BusyBox v1.36.1 (Ubuntu 1:1.36.1-6ubuntu3.1) built-in shell (ash)
Enter 'help' for a list of built-in commands.

sh: can't access tty; job control turned off
~ #
```

<img width="1189" height="983" alt="成功開機進入 BusyBox shell" src="https://github.com/user-attachments/assets/4454ce8e-f452-4e3d-9043-21efd4797464" />

## `exit` init shell 以後 kernel panic `Attempted to kill init!`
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

## `boot.sh` 給 Codespace 一個開機鍵的概念
Note: 執行前 `~/week0` 裡需要 `kernel` 和 `rootfs`, 而且它打包的是 `~/week0/rootfs/init`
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
當執行 `./boot.sh` 可以用 QEMU 開啟剛剛 build 的小 Linux
1. 在 Codespace 執行, 所以 `#! /bin/bash`
2. 開機鍵每次都會重新打包一次 `init`, 這樣每一次有更動 `init` 的時候, 會自動跟到最新 `(find . | cpio -o -H newc | gzip) > "../riley-build-261230.cpio.gz"`
3. 當找不到 kernel file 的時候, 會有 error msg 提示
4. QEMU 開機

```bash
#! /bin/bash

cd ~/week0/rootfs

(find . | cpio -o -H newc | gzip) > "../riley-build-261230.cpio.gz"

cd ../

if [ ! -f "./kernel/boot/vmlinuz-6.8.0-163-generic" ]
then
    echo "Cannot find kernel file vmlinuz. Please download the vmlinuz."
    exit 1
fi

qemu-system-x86_64 -kernel kernel/boot/vmlinuz-6.8.0-163-generic -m 512 -nographic -append console=ttyS0 -initrd riley-build-261230.cpio.gz
```

## Question

### 1. 為什麼要在 QEMU 裡練習?

因為 kernel module 會直接影響現在正在用的電腦. 畢竟是練習用的, 可能會有很多問題, 需要停用或修改, 這樣會直接影響到現在使用的電腦, 我們至少要模擬過結果

### 2. `/dev/kvm` 為什麼 `NO_PERMISSION`?

`crw-rw---- 1 root 109`, 意思是只有 `root` 和群組 `109` 可以讀寫 `/dev/kvm`, 而帳號 `codespace` 兩個都不是

### 3. `cpio -i` 是打包嗎? 和 `-o`, `-t` 差在哪?
- `cpio -i`: in, 從封存檔取出檔案 (解開)
- `cpio -o`: out, 把檔案寫成封存檔 (打包)
- `cpio -t`: table, 只列出內容, 不解開

### 4. `zcat <xxxx.cpio.gz> | cpio -t` 的功用是什麼?
只看封存檔裡有什麼, 不真的解開
- `zcat`: 解壓縮, 把結果送到畫面, 不改動原檔
- (補充) `gzip`: 壓縮
- - `cpio -t`: table, 只列出內容, 不解開
