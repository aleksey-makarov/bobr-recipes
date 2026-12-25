# Running QEMU from a store

In the store, set both the build goals and the runner variant in
`bobr.values.ncl`. For example:

```nickel
{
  build.goals = ["qemu_image", "initrd", "linux_bzimage"],
  qemu = 'plain,
}
```

```sh
bobr-config --generate ./bobr.ncl
bobr ./request.json
./run-qemu.sh -name 'My guest'
```

For Weston use `qemu_weston_image` and `'weston`; for GNOME (the default)
use `qemu_gnome_image` and `'gnome`. Selecting a variant does not change
the build goals. Regenerate after updating the recipes or moving the store.

The generated Bash script needs Bash 4.4 or newer, Python 3 (standard
library), host `qemu-system-x86_64` with KVM, and `mkfs.ext4` on first use.
Plain uses the terminal; the desktops also open an SDL/OpenGL window with
virtio GPU and Venus. The serial console and QEMU monitor share stdio.
Additional command-line arguments are passed through to QEMU unchanged.
The script creates a persistent 1 GiB ext4 `bobr-home.img` in the store.
Do not start multiple guests using this disk at once.

## qemu.json v1

The generator writes this file alongside `run-qemu.sh` and `request.json`.
For the plain example above:

```json
{
  "version": 1,
  "variant": "plain",
  "kernel": "object-refs/linux-bzimage/bzImage",
  "initrd": "object-refs/initrd/initramfs.img",
  "rootfs": "object-refs/qemu-image/erofs-rootfs.erofs",
  "memory_mib": 2048,
  "smp": 2
}
```

All seven keys are required exactly once. No other keys are accepted.
`version` is the integer 1; `variant` is `plain`, `weston` or `gnome`.
`memory_mib` and `smp` are positive integers, not booleans. Both desktops
default to 4096 MiB and two vCPUs and use `qemu-weston-image` or
`qemu-gnome-image` instead of `qemu-image` in the rootfs path.

Resolve symlinks to `qemu.json` before reading it. The three artifact names
are nonempty paths relative to the resolved file's directory, not the
caller's working directory. For example, if `store/qemu.json` links to
`../target/settings.json`, the generated paths use `target/object-refs/`.
The launcher scripts and `bobr-home.img` still belong to the original store.
Read the file and follow the current `object-refs` links on each launch.
Generation does not require the artifacts to exist. Launch requires readable,
nonempty files. Use a trusted store: these paths are not a sandbox.
QEMU options, guest command line, display, networking, writable disks and
socket paths are launcher policy, not JSON settings.

## Optional diagnostics

By default the script does not create sockets. To enable either or both:

```sh
sockets=$(mktemp -d)
BOBR_QEMU_TTYS1="$sockets/tty" BOBR_QEMU_QMP="$sockets/qmp" ./run-qemu.sh
```

Use distinct, unused absolute paths in a private directory you own (mode
0700), without commas and at most 107 bytes each on Linux. QEMU listens
without waiting for a client. Keep these sockets private: ttyS1 provides a
guest **root shell** and QMP controls the VM. From another terminal you
can use `bobr-recipes/tools/bobr-agent-exec-guest.py --sock /path/to/tty id`.
Remove the temporary directory after the VM exits.

## Inspect the command without booting

With the artifacts available, substitute a recorder for the QEMU executable.
The script still checks or creates the home disk. Keep the NUL-separated
file to compare argument boundaries with another launcher.

```sh
capture=$(mktemp -d)
cat > "$capture/qemu-system-x86_64" <<'EOF'
#!/usr/bin/env bash
printf '%s\0' "$@" > "$QEMU_ARGS"
EOF
chmod +x "$capture/qemu-system-x86_64"
PATH="$capture:$PATH" QEMU_ARGS="$capture/argv" ./run-qemu.sh
tr '\0' '\n' < "$capture/argv"
```
