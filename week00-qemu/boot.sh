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
