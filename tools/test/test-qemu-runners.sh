#!/usr/bin/env bash

# The generated script uses the configured store through a symlinked checkout.

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
temporary="$(mktemp -d)"
trap 'rm -rf "${temporary}"' EXIT

fail() {
  echo "test-qemu-runners.sh: $*" >&2
  exit 1
}

store="${temporary}/store with spaces"
fake_bin="${temporary}/bin"
mkdir -p \
  "${store}/object-refs/linux-bzimage" \
  "${store}/object-refs/initrd" \
  "${store}/object-refs/qemu-image" \
  "${store}/object-refs/qemu-gnome-image" \
  "${store}/object-refs/qemu-weston-image" \
  "${fake_bin}"
ln -s "${repo_root}" "${store}/bobr-recipes"

printf 'kernel\n' > "${store}/object-refs/linux-bzimage/bzImage"
printf 'initrd\n' > "${store}/object-refs/initrd/initramfs.img"
printf 'rootfs\n' > "${store}/object-refs/qemu-image/erofs-rootfs.erofs"
printf 'gnome rootfs\n' > "${store}/object-refs/qemu-gnome-image/erofs-rootfs.erofs"
printf 'weston rootfs\n' > "${store}/object-refs/qemu-weston-image/erofs-rootfs.erofs"

cat > "${fake_bin}/qemu-system-x86_64" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "${QEMU_ARGS:?}"
EOF
cat > "${fake_bin}/mkfs.ext4" <<'EOF'
#!/usr/bin/env bash
[[ "$1" == -q && -f "$2" ]] || exit 1
printf 'formatted\n' >> mkfs.calls
EOF
chmod +x "${fake_bin}/qemu-system-x86_64" "${fake_bin}/mkfs.ext4"

cd "${store}"
cat > qemu-script.ncl <<'EOF'
let values = import "bobr.values.ncl" in
let result = (import "bobr-recipes/config.ncl") {} values in
let script = std.record.values result.meta.outputs
  |> std.array.filter (fun output => output.path == "%{values.meta.work_dir}/run-qemu.sh")
  |> std.array.first in
script.content
EOF

check_runner() {
  local runner="$1" rootfs_name="$2" display="$3" args_file
  args_file="${temporary}/${runner}.args"
  cat > bobr.values.ncl <<EOF
{
  meta.work_dir = "${store}",
  meta.entry_path = "${store}/bobr.ncl",
  bobr.qemu = '${runner},
}
EOF
  nickel export --format raw qemu-script.ncl > run-qemu.sh
  QEMU_ARGS="${args_file}" PATH="${fake_bin}:${PATH}" \
    bash ./run-qemu.sh -name test-guest

  grep -Fx "${store}/object-refs/linux-bzimage/bzImage" "${args_file}" >/dev/null \
    || fail "${runner} did not use the workspace kernel"
  grep -Fx "${store}/object-refs/initrd/initramfs.img" "${args_file}" >/dev/null \
    || fail "${runner} did not use the workspace initrd"
  grep -F "file=${store}/object-refs/${rootfs_name}/erofs-rootfs.erofs," "${args_file}" >/dev/null \
    || fail "${runner} did not use the workspace rootfs"
  grep -F "file=${store}/bobr-home.img," "${args_file}" >/dev/null \
    || fail "${runner} did not use the store home image"
  grep -Fx "${display}" "${args_file}" >/dev/null \
    || fail "${runner} did not use the expected display"
  rg -xq "test-guest" "${args_file}" || fail "${runner} did not forward arguments"
}

check_runner plain qemu-image none
check_runner gnome qemu-gnome-image 'sdl,gl=on'
check_runner weston qemu-weston-image 'sdl,gl=on'
[[ "$(cat mkfs.calls)" == formatted ]] || fail "home image was formatted more than once"
[[ "$(stat -c %s bobr-home.img)" == 1073741824 ]] || fail "home image size is incorrect"

echo "QEMU runner tests passed"
