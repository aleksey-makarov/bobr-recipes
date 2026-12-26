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

The generated script needs Bash, host `qemu-system-x86_64` with KVM,
and `mkfs.ext4` on first use.
Plain uses the terminal; the desktops also open an SDL/OpenGL window with
virtio GPU and Venus. The serial console and QEMU monitor share stdio.
Additional command-line arguments are passed through to QEMU unchanged.
The script creates a persistent 1 GiB ext4 `bobr-home.img` in the store.
Do not start multiple guests using this disk at once.

For external launchers, set `mk_qemu_json = true` at the top level of
`bobr.values.ncl` and regenerate to write
[`qemu.json`](https://github.com/aleksey-makarov/bobr-mcp/blob/master/qemu/QEMU_JSON.md).
The default (`false`) leaves any existing file untouched. The manual
launcher never reads it.
