#!/usr/bin/env bash

# Generate both outputs through a symlinked checkout and capture the exact argv.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
temporary="$(mktemp -d)"
trap 'rm -rf "${temporary}"' EXIT

fail() {
  echo "test-qemu-runners.sh: $*" >&2
  exit 1
}

store="${temporary}/store with spaces,comma"
refs="${store}/object-refs"
mkdir -p "${refs}"/{linux-bzimage,initrd,qemu-image,qemu-gnome-image,qemu-weston-image} "${temporary}/bin"
ln -s "${repo_root}" "${store}/bobr-recipes"
printf 'kernel\n' > "${refs}/linux-bzimage/bzImage"
printf 'initrd\n' > "${refs}/initrd/initramfs.img"
for image in qemu-image qemu-gnome-image qemu-weston-image; do
  echo "${image}" > "${refs}/${image}/erofs-rootfs.erofs"
done

cd "${temporary}"
unset BOBR_QEMU_TTYS1 BOBR_QEMU_QMP
export PATH="${temporary}/bin:${PATH}" QEMU_ARGS="${temporary}/argv"
cat > bin/qemu-system-x86_64 <<'EOF'
#!/usr/bin/env bash
printf '%s\0' "$@" > "${QEMU_ARGS:?}"
EOF
cat > bin/mkfs.ext4 <<'EOF'
#!/usr/bin/env bash
[[ "$1" == -q && -f "$2" ]] || exit 1
printf 'formatted\n' >> mkfs.calls
EOF
chmod +x bin/qemu-system-x86_64 bin/mkfs.ext4

runner="${store}/run-qemu.sh"
config="${store}/qemu.json"
check_runner() {
  local variant="$1" image="$2" memory="$3"
  local -a guest
  nickel export <<EOF > outputs.json
let cfg = (import "${store}/bobr-recipes/config.ncl") {} {
  meta.work_dir = "${store}",
  meta.entry_path = "${store}/bobr.ncl",
  qemu = '${variant},
} in
let outputs = cfg.meta.outputs in
{ script = outputs.run_qemu.content, settings = outputs.qemu.content }
EOF
  jq -r .script outputs.json > "${runner}"
  jq .settings outputs.json > "${config}"
  jq -e --arg variant "${variant}" --arg image "${image}" --argjson memory "${memory}" '
    . == {
      version: 1, variant: $variant, memory_mib: $memory, smp: 2,
      kernel: "object-refs/linux-bzimage/bzImage",
      initrd: "object-refs/initrd/initramfs.img",
      rootfs: ("object-refs/" + $image + "/erofs-rootfs.erofs")
    }' "${config}" >/dev/null || fail "wrong settings for ${variant}"

  # The default command line must stay identical, including stdio and SDL.
  if [[ "${variant}" == plain ]]; then
    guest=(-machine q35 -m 2048 -display none)
  else
    guest=(
      -object 'memory-backend-memfd,id=mem,size=4096M,share=on'
      -machine 'q35,memory-backend=mem' -m 4096
      -vga none -device 'virtio-gpu-gl,blob=true,hostmem=4G,venus=true'
      -display 'sdl,gl=on' -device virtio-keyboard-pci -device virtio-tablet-pci
    )
  fi
  printf '%s\0' -enable-kvm -cpu host -smp 2 "${guest[@]}" \
    -kernel "${refs}/linux-bzimage/bzImage" -initrd "${refs}/initrd/initramfs.img" \
    -drive "file=${refs//,/,,}/${image}/erofs-rootfs.erofs,format=raw,if=virtio,readonly=on" \
    -drive "file=${store//,/,,}/bobr-home.img,format=raw,if=virtio" \
    -nic user,model=virtio-net-pci -serial mon:stdio \
    -append 'root=/dev/vda ro rootfstype=erofs systemd.volatile=overlay console=ttyS0 net.ifnames=0' \
    -no-reboot -name 'test guest' '' > expected
  bash "${runner}" -name 'test guest' ''
  cmp expected "${QEMU_ARGS}" || fail "unexpected argv for ${variant}"
}

check_runner plain qemu-image 2048
check_runner gnome qemu-gnome-image 4096
check_runner weston qemu-weston-image 4096
[[ "$(cat mkfs.calls)" == formatted ]] || fail "home image was formatted more than once"
[[ "$(stat -c %s "${store}/bobr-home.img")" == 1073741824 ]] || fail "home image size is incorrect"

reject() {
  rm -f "${QEMU_ARGS}"
  if bash "${runner}" >out 2>err || [[ -e "${QEMU_ARGS}" || ! -s err ]]; then
    fail "expected failure before launching QEMU: $1"
  fi
}

# Change the settings without regenerating the script.
cp "${config}" valid.json
rm "${config}"
reject missing
echo '{' > "${config}"
reject malformed
sed '1s/{/{"version":1,/' valid.json > "${config}"
reject duplicate
for change in 'del(.kernel)' '.args = []' '.version = 2' '.version = true' \
  '.variant = "other"' '.memory_mib = false' '.memory_mib = 0' '.smp = -1' '.smp = 1.5' \
  '.kernel = ""' '.initrd = "/absolute"' '.rootfs = null' '.rootfs = "missing"' \
  '.kernel += "\u0000more"'; do
  jq "${change}" valid.json > "${config}"
  reject "${change}"
done

cp "${refs}/linux-bzimage/bzImage" "${store}/new kernel"
cp "${refs}/initrd/initramfs.img" "${store}/new initrd"
printf 'disk\n' > "${store}/disk,readonly=off"
jq '.kernel = "new kernel" | .initrd = "new initrd" | .rootfs = "disk,readonly=off"
    | .memory_mib = 3072 | .smp = 3' valid.json > "${config}"
tty="${temporary}/tty"
qmp="${temporary}/qmp"
BOBR_QEMU_TTYS1="${tty}" bash "${runner}"
grep -azFxq -- -qmp "${QEMU_ARGS}" && fail "unexpected QMP"
BOBR_QEMU_QMP="${qmp}" bash "${runner}"
[[ "$(grep -azFxc -- -serial "${QEMU_ARGS}")" == 1 ]] || fail "unexpected ttyS1"

BOBR_QEMU_TTYS1="${tty}" BOBR_QEMU_QMP="${qmp}" bash "${runner}"
tr '\0' '\n' < "${QEMU_ARGS}" > lines
for arg in "${store}/new kernel" "${store}/new initrd" \
  "file=${store//,/,,}/disk,,readonly=off,format=raw,if=virtio,readonly=on" \
  'memory-backend-memfd,id=mem,size=3072M,share=on' 3072 3 -qmp \
  "unix:${tty},server=on,wait=off" "unix:${qmp},server=on,wait=off"; do
  grep -Fxq -- "${arg}" lines || fail "missing argument: ${arg}"
done

mkdir -m 0755 public
BOBR_QEMU_TTYS1="${temporary}/public/tty" reject public
BOBR_QEMU_QMP="${qmp},server=off" reject comma
BOBR_QEMU_QMP="${temporary}/lines" reject existing
BOBR_QEMU_QMP="${tty}" BOBR_QEMU_TTYS1="${tty}" reject same

# Both directories have boot files. A linked config selects the target's
# artifacts, but not a different home disk or launcher.
target="${temporary}/target"
mkdir "${target}"
cp -r "${refs}" "${target}/object-refs"
echo 'target kernel' > "${target}/object-refs/linux-bzimage/bzImage"
cp valid.json "${target}/settings.json"
ln -sf ../target/settings.json "${config}"
bash "${runner}"
for arg in "${target}/object-refs/linux-bzimage/bzImage" "${target}/object-refs/initrd/initramfs.img" \
  "file=${target}/object-refs/qemu-weston-image/erofs-rootfs.erofs,format=raw,if=virtio,readonly=on" \
  "file=${store//,/,,}/bobr-home.img,format=raw,if=virtio"; do
  grep -azFxq -- "${arg}" "${QEMU_ARGS}" || fail "linked config: expected ${arg}"
done
rm "${config}"

jq '.variant = "plain"' valid.json > "${config}"
mv "${refs}/linux-bzimage" original
ln -s "${temporary}/original" "${refs}/linux-bzimage"
bash "${runner}"
tr '\0' '\n' < "${QEMU_ARGS}" > lines
grep -Fxq none lines || fail "did not read the changed variant"
mkdir empty
ln -sfn "${temporary}/empty" "${refs}/linux-bzimage"
reject "changed kernel link"
touch empty/bzImage
reject "empty kernel"

echo "QEMU runner tests passed"
