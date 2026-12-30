let recipe = import "../recipe-lib.ncl" in

fun pkgs =>
  let initrd_files_files = {
    name = "initrd-files-files",
    tag = "Tree",
    config = {
      tree = {
        entries = [
          {
            type = "symlink",
            path = "init",
            target = "usr/lib/systemd/systemd",
          },
          {
            type = "symlink",
            path = "bin",
            target = "usr/bin",
          },
          {
            type = "symlink",
            path = "sbin",
            target = "usr/bin",
          },
          {
            type = "symlink",
            path = "lib",
            target = "usr/lib",
          },
          {
            type = "symlink",
            path = "lib64",
            target = "usr/lib64",
          },
          {
            type = "dir",
            path = "dev",
          },
          {
            type = "dir",
            path = "etc",
          },
          {
            type = "file",
            path = "etc/group",
            text = "root:x:0:\nnobody:x:65534:\n",
            executable = false,
          },
          {
            type = "file",
            path = "etc/initrd-release",
            text = "NAME=\"bobr initrd\"\nID=bobr-initrd\nVERSION_ID=1\n",
            executable = false,
          },
          {
            type = "symlink",
            path = "etc/mtab",
            target = "/proc/self/mounts",
          },
          {
            type = "symlink",
            path = "etc/os-release",
            target = "initrd-release",
          },
          {
            type = "file",
            path = "etc/passwd",
            text = "root:x:0:0:root:/root:/usr/bin/false\nnobody:x:65534:65534:nobody:/nonexistent:/usr/bin/false\n",
            executable = false,
          },
          {
            type = "dir",
            path = "proc",
          },
          {
            type = "dir",
            path = "root",
          },
          {
            type = "dir",
            path = "run",
          },
          {
            type = "dir",
            path = "sys",
          },
          {
            type = "dir",
            path = "sysroot",
          },
          {
            type = "dir",
            path = "tmp",
          },
          {
            type = "dir",
            path = "usr/bin",
          },
          {
            type = "dir",
            path = "usr/lib",
          },
          {
            type = "symlink",
            path = "usr/lib64",
            target = "lib",
          },
          {
            type = "dir",
            path = "usr/lib/systemd/system/sysinit.target.wants",
          },
          {
            type = "dir",
            path = "usr/lib/systemd/system/sockets.target.wants",
          },
          {
            type = "dir",
            path = "usr/lib/udev/rules.d",
          },
          {
            type = "symlink",
            path = "usr/sbin",
            target = "bin",
          },
          {
            type = "dir",
            path = "var/lib/systemd",
          },
          {
            type = "dir",
            path = "var/log",
          },
          # /var/run and /var/lock must be symlinks into /run, or systemd taints
          # the manager with 'var-run-bad'. (The real rootfs has these via
          # base_filesystem; the initrd builds its own minimal /var.)
          {
            type = "symlink",
            path = "var/run",
            target = "../run",
          },
          {
            type = "symlink",
            path = "var/lock",
            target = "../run/lock",
          },
          {
            type = "file",
            path = "usr/lib/udev/rules.d/99-systemd-minimal.rules",
            text = "SUBSYSTEM==\"block\", TAG+=\"systemd\"\n",
            executable = false,
          },
          {
            type = "symlink",
            path = "usr/lib/systemd/system/sysinit.target.wants/systemd-udevd.service",
            target = "../systemd-udevd.service",
          },
          {
            type = "symlink",
            path = "usr/lib/systemd/system/sysinit.target.wants/systemd-udev-trigger.service",
            target = "../systemd-udev-trigger.service",
          },
          {
            type = "symlink",
            path = "usr/lib/systemd/system/sockets.target.wants/systemd-udevd-control.socket",
            target = "../systemd-udevd-control.socket",
          },
          {
            type = "symlink",
            path = "usr/lib/systemd/system/sockets.target.wants/systemd-udevd-kernel.socket",
            target = "../systemd-udevd-kernel.socket",
          },
          {
            type = "symlink",
            path = "usr/lib/systemd/system/sockets.target.wants/systemd-udevd-varlink.socket",
            target = "../systemd-udevd-varlink.socket",
          },
        ],
      },
    },
    inputs = {},
  }
  in

  let initrd_files = {
    name = "initrd-files",
    tag = "FsTreeImport",
    config = {
      install = {
        rules = [
          recipe.install.fs_tree_root_default_rule,
        ],
      },
    },
    inputs = {
      input = initrd_files_files,
    },
  }
  in

  let initrd_systemd = {
    name = "initrd-systemd",
    tag = "TreeSubset",
    deps = {
      build = [],
      runtime = [
        pkgs.c_runtime,
      ],
      runtime_justified = [
        { package = pkgs.openssl_libs, reason = "The initrd copy of libsystemd-shared dynamically loads libcrypto" },
      ],
    },
    config = {
      "include" = [
        "usr/bin/systemctl",
        "usr/bin/udevadm",
        "usr/lib/libsystemd-shared-*.so",
        "usr/lib/systemd/libsystemd-core-*.so",
        "usr/lib/systemd/libsystemd-shared-*.so",
        "usr/lib/systemd/systemd",
        "usr/lib/systemd/systemd-executor",
        "usr/lib/systemd/systemd-sysroot-fstab-check",
        "usr/lib/systemd/systemd-udevd",
        "usr/lib/systemd/systemd-volatile-root",
        "usr/lib/systemd/system-generators/systemd-fstab-generator",
        # Autoload kernel modules by modalias during udev coldplug (kmod
        # builtin), so virtio_blk gets loaded and /dev/vda appears.
        "usr/lib/udev/rules.d/80-drivers.rules",
        "usr/lib/systemd/system/basic.target",
        "usr/lib/systemd/system/initrd-cleanup.service",
        "usr/lib/systemd/system/initrd-fs.target",
        "usr/lib/systemd/system/initrd-parse-etc.service",
        "usr/lib/systemd/system/initrd-root-device.target",
        "usr/lib/systemd/system/initrd-root-fs.target",
        "usr/lib/systemd/system/initrd-switch-root.service",
        "usr/lib/systemd/system/initrd-switch-root.target",
        "usr/lib/systemd/system/initrd-udevadm-cleanup-db.service",
        "usr/lib/systemd/system/initrd-usr-fs.target",
        "usr/lib/systemd/system/initrd.target",
        "usr/lib/systemd/system/local-fs-pre.target",
        "usr/lib/systemd/system/local-fs.target",
        "usr/lib/systemd/system/paths.target",
        "usr/lib/systemd/system/shutdown.target",
        "usr/lib/systemd/system/slices.target",
        "usr/lib/systemd/system/sockets.target",
        "usr/lib/systemd/system/soft-reboot.target",
        "usr/lib/systemd/system/swap.target",
        "usr/lib/systemd/system/sysinit.target",
        "usr/lib/systemd/system/systemd-udev-load-credentials.service",
        "usr/lib/systemd/system/systemd-udev-trigger.service",
        "usr/lib/systemd/system/systemd-udevd-control.socket",
        "usr/lib/systemd/system/systemd-udevd-kernel.socket",
        "usr/lib/systemd/system/systemd-udevd-varlink.socket",
        "usr/lib/systemd/system/systemd-udevd.service",
        "usr/lib/systemd/system/systemd-volatile-root.service",
        "usr/lib/systemd/system/timers.target",
        "usr/lib/systemd/system/tmp.mount",
      ],
    },
    inputs = {
      tree = pkgs.systemd,
    },
  }
  in

  let initrd_kmod = {
    name = "initrd-kmod",
    tag = "TreeSubset",
    deps = {
      build = [],
      runtime = [
        pkgs.c_runtime,
        pkgs.openssl_libs,
        pkgs.xz_libs,
        pkgs.zstd,
        pkgs.zlib,
      ],
    },
    config = {
      "include" = [
        "usr/bin/kmod",
        "usr/lib/libkmod.so*",
        "usr/bin/depmod",
        "usr/bin/insmod",
        "usr/bin/lsmod",
        "usr/bin/modinfo",
        "usr/bin/modprobe",
        "usr/bin/rmmod",
      ],
    },
    inputs = {
      tree = pkgs.kmod,
    },
  }
  in

  let initrd_util_linux = {
    name = "initrd-util-linux",
    tag = "TreeSubset",
    deps = {
      build = [],
      runtime = [
        pkgs.c_runtime,
      ],
    },
    config = {
      "include" = [
        "usr/bin/mount",
        "usr/bin/umount",
        "usr/lib/libblkid.so*",
        "usr/lib/libmount.so*",
      ],
    },
    inputs = {
      tree = pkgs.util_linux,
    },
  }
  in

  let initrd_c_runtime = {
    name = "initrd-c-runtime",
    tag = "TreeSubset",
    deps = {
      build = [],
      runtime = [],
    },
    config = {
      "include" = [
        "usr/lib/ld-linux-x86-64.so.2",
        "usr/lib/libc.so.6",
        "usr/lib/libgcc_s.so.1",
        "usr/lib/libm.so.6",
      ],
    },
    inputs = {
      tree = pkgs.c_runtime,
    },
  }
  in

  let initrd_openssl = {
    name = "initrd-openssl",
    tag = "TreeSubset",
    deps = {
      build = [],
      runtime = [
        pkgs.c_runtime,
      ],
    },
    config = {
      "include" = [
        "usr/lib/libcrypto.so*",
      ],
    },
    inputs = {
      tree = pkgs.openssl_libs,
    },
  }
  in

  let initrd_xz = {
    name = "initrd-xz",
    tag = "TreeSubset",
    deps = {
      build = [],
      runtime = [
        pkgs.c_runtime,
      ],
    },
    config = {
      "include" = [
        "usr/lib/liblzma.so*",
      ],
    },
    inputs = {
      tree = pkgs.xz_libs,
    },
  }
  in

  let initrd_zstd = {
    name = "initrd-zstd",
    tag = "TreeSubset",
    deps = {
      build = [],
      runtime = [
        pkgs.c_runtime,
      ],
    },
    config = {
      "include" = [
        "usr/lib/libzstd.so*",
      ],
    },
    inputs = {
      tree = pkgs.zstd,
    },
  }
  in

  let initrd_zlib = {
    name = "initrd-zlib",
    tag = "TreeSubset",
    deps = {
      build = [],
      runtime = [
        pkgs.c_runtime,
      ],
    },
    config = {
      "include" = [
        "usr/lib/libz.so*",
      ],
    },
    inputs = {
      tree = pkgs.zlib,
    },
  }
  in

  # Boot-critical kernel modules + depmod metadata, taken from the linux
  # fs-tree. The rootfs is EROFS on virtio-blk (/dev/vda); with VIRTIO_BLK=m
  # the driver must be present here so udev can autoload it by modalias and the
  # device appears. EROFS/overlayfs are built-in, so only the block driver is
  # needed. `modules.*` are depmod's alias/dep tables kmod reads to resolve and
  # load the module; the full module set lives in the rootfs (linux_modules).
  let initrd_modules = {
    name = "initrd-modules",
    tag = "TreeSubset",
    config = {
      "include" = [
        "usr/lib/modules/*/kernel/drivers/block/virtio_blk.ko*",
        "usr/lib/modules/*/modules.*",
      ],
    },
    inputs = {
      tree = pkgs.linux,
    },
  }
  in

  let initrd_rootfs = {
    name = "initrd-rootfs",
    tag = "TreeMerge",
    config = {},
    inputs =
      recipe.numbered_inputs [
        initrd_files,
        initrd_systemd,
        initrd_kmod,
        initrd_util_linux,
        initrd_c_runtime,
        initrd_openssl,
        initrd_xz,
        initrd_zstd,
        initrd_zlib,
        initrd_modules,
      ],
  }
  in

  let mk_initramfs_script = {
    name = "mk-initramfs-script",
    tag = "Source",
    object_hash = import "mk-initramfs.sh.fsobj-hash" as 'Text,
    origin = {
      tag = "RecipePath",
      path = "linux/mk-initramfs.sh",
    },
  }
  in

  # Tools to pack the initramfs: the kernel's gen_init_cpio plus the shell and
  # the find/sort used to generate its spec file.
  let initrd_build_rootfs = {
    name = "initrd-build-rootfs",
    tag = "RootfsClosure",
    config = {},
    inputs = {
      gen_init_cpio = pkgs.gen_init_cpio,
      bash = pkgs.bash,
      coreutils = pkgs.coreutils,
      findutils = pkgs.findutils,
    },
  }
  in

  # The initramfs image: a plain-object directory holding a single
  # `initramfs.img` (the cpio archive has no per-file ownership of its own), so
  # the boot artifact is `<object>/initramfs.img`. Runs as root to read the
  # packed tree's real ownership; see linux/mk-initramfs.sh.
  let initrd = {
    name = "initrd",
    tag = "Sandbox",
    config = {
      steps = [
        {
          name = "mk_initramfs",
          run_as = "root",
          cwd = "@{out}",
          argv = ["@{script}"],
        },
      ],
    },
    inputs = {
      _rootfs = initrd_build_rootfs,
      _tree = pkgs.initrd_rootfs,
      script = mk_initramfs_script,
    },
  }
  in

  {
    # Only the two useful entry points: the packed image, and the tree it packs
    # (which the rootfs checks in tests/tests.ncl inspect on its own, since it
    # reaches bobr as a `_tree` input rather than a build rootfs). The per-package
    # subsets feeding that tree stay local to this module.
    include [
      initrd_rootfs,
      initrd,
    ],
  }
