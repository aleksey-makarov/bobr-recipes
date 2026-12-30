# NetworkManager -- the network configuration daemon and its client library
# libnm. gnome-settings-daemon requires NetworkManager unconditionally on Linux,
# and gnome-shell's network indicator uses the NM-1.0 typelib; both come from
# here. Meson build tuned for a QEMU/virtio guest, roughly as a distro's
# server/cloud image builds it: the core daemon, libnm, nmcli and introspection
# are on; the keyfile connection store (the modern default) is used. Hardware and
# features that make no sense in the VM or would pull extra stacks are off --
# Wi-Fi/wext/iwd, PPP, ModemManager/ofono (mobile broadband), Open vSwitch, team,
# Bluetooth DUN, nmtui (newt), cloud-setup and connectivity check (libcurl),
# SELinux, audit, eBPF, NBFT, docs/man/tests. Crypto uses NSS; session tracking
# and suspend/resume go through systemd-logind.
# Configure version and hash through `pkgs.networkmanager_src`.
fun pkgs =>
  let networkmanager_src = {
    nvchecker = {
      source = "git",
      git = "https://gitlab.freedesktop.org/NetworkManager/NetworkManager.git",
      include_regex = "\\d+\\.\\d*[02468]\\.\\d+",
    },
    version | default = "1.58.1",
    name = "networkmanager-src-%{version}",
    tag = "Source",
    object_hash | default = "262864cfd198123d3e5dbe91937441b97ee9059d6d712e1a5bfbb1c54668d14d",
    origin = {
      tag = "Http",
      url = "https://gitlab.freedesktop.org/api/v4/projects/411/packages/generic/NetworkManager/%{version}/NetworkManager-%{version}.tar.xz",
    },
  }
  in

  let networkmanager = {
    name = "networkmanager-%{inputs.source.version}",
    tag = "Meson",
    deps = {
      build = [
        pkgs.glib,
        pkgs.util_linux,
        pkgs.systemd_dev,
        pkgs.dbus,
        pkgs.libndp,
        pkgs.nss,
        pkgs.nspr,
        pkgs.libpsl,
        pkgs.readline,
        pkgs.polkit,
        pkgs.gobject_introspection,
        pkgs.python,
        pkgs.perl,
        pkgs.gettext,
        pkgs.pkgconf,
      ],
      runtime = [
        pkgs.c_runtime,
        pkgs.glib,
        pkgs.systemd_libs,
        pkgs.libndp,
        pkgs.nss,
        pkgs.nspr,
        pkgs.libpsl,
        pkgs.readline,
      ],
      runtime_justified = [
        { package = pkgs.dbus, reason = "NetworkManager exposes its public service on the system D-Bus" },
        { package = pkgs.polkit, reason = "NetworkManager delegates privileged authorization to polkit" },
      ],
    },
    config = {
      setup_args = [
        "--buildtype=release",
        "--libdir=/usr/lib",
        # Merged-usr: /usr/sbin is a symlink to bin, so send the daemon there.
        "--sbindir=/usr/bin",
        "-Dcrypto=nss",
        "-Dintrospection=true",
        "-Dvapi=false",
        "-Dnmcli=true",
        "-Dnmtui=false",
        "-Dwifi=false",
        "-Dwext=false",
        "-Diwd=false",
        "-Dppp=false",
        "-Dmodem_manager=false",
        "-Dofono=false",
        "-Dovs=false",
        "-Dteamdctl=false",
        "-Dbluez5_dun=false",
        "-Dnm_cloud_setup=false",
        "-Dconcheck=false",
        "-Dnbft=false",
        "-Debpf=false",
        # AGENTS: CLAT independently pulls in libbpf even with eBPF disabled.
        "-Dclat=false",
        "-Dselinux=false",
        "-Dlibaudit=no",
        "-Dpolkit=true",
        "-Dsession_tracking=systemd",
        "-Dsuspend_resume=systemd",
        "-Dlibpsl=true",
        "-Dreadline=libreadline",
        "-Ddocs=false",
        "-Dman=false",
        "-Dtests=no",
      ],
      # NetworkManager-initrd.service is a dracut-in-initramfs unit; it declares
      # the same D-Bus name (org.freedesktop.NetworkManager) as the normal
      # service, so systemd loads it, sees the bus name claimed twice and logs a
      # boot-time error. We have no NM-in-initramfs, so drop the unit.
      post_install = {
        name = "drop_initrd_unit",
        run_as = "root",
        argv = ["/bin/sh", "-ec", "rm -f /usr/lib/systemd/system/NetworkManager-initrd.service"],
      },
    },
    inputs = {
      source = pkgs.networkmanager_src,
    },
  }
  in

  {
    include [
      networkmanager_src,
      networkmanager,
    ],
  }
