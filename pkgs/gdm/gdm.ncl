let recipe = import "../../recipe-lib.ncl" in
# gdm -- GNOME Display Manager. Two roles here: it provides the Gdm-1.0 typelib
# (from libgdm) that gnome-shell imports at startup (the login/greeter machinery
# runs inside gnome-shell itself), and it is the login/session launcher we use
# to start the Wayland GNOME session. Meson build, Wayland-only: X11/XDMCP
# support, Plymouth, SELinux and Linux audit are all off, so the X server, GTK3
# (only pulled in by XDMCP), and plymouth are not needed. logind provider is
# systemd. PAM config is left as 'none' at build time; the actual PAM files are
# wired into the rootfs separately.
# Configure version and hash through `pkgs.gdm_src`.
fun pkgs =>
  # download.gnome.org groups gdm tarballs by major version ("50" for 50.1).
  let series = recipe.version_prefix 1 in

  let gdm_src = {
    nvchecker = {
      source = "git",
      git = "https://gitlab.gnome.org/GNOME/gdm.git",
      include_regex = "\\d+(?:\\.\\d+)+",
    },
    version | default = "51.2",
    name = "gdm-src-%{version}",
    tag = "Source",
    object_hash | default = "b9e5f940ba8a4a2a488f84f756c1be5b79c520931e054e82db4fe91d37feb03d",
    origin = {
      tag = "Http",
      url = "https://download.gnome.org/sources/gdm/%{series version}/gdm-%{version}.tar.xz",
    },
  }
  in

  let gdm = {
    name = "gdm-%{inputs.source.version}",
    tag = "Meson",
    deps = {
      build = [
        pkgs.glib,
        pkgs.accountsservice,
        pkgs.polkit,
        pkgs.systemd_dev,
        pkgs.libgudev,
        pkgs.json_glib,
        pkgs.linux_pam,
        pkgs.dbus,
        pkgs.dconf,
        pkgs.gobject_introspection,
        pkgs.python,
        pkgs.gettext,
        pkgs.pkgconf,
      ],
      runtime = [
        pkgs.c_runtime,
        pkgs.glib,
        pkgs.accountsservice,
        pkgs.polkit,
        pkgs.systemd_libs,
        pkgs.libgudev,
        pkgs.json_glib,
        pkgs.linux_pam,
      ],
      runtime_justified = [
        { package = pkgs.dbus, reason = "GDM coordinates login services over the system D-Bus" },
        # dconf is the GSettings backend (a GIO module glib dlopens, not a link
        # dep) and gdm's session launcher; declare it so the closure ships it.
        { package = pkgs.dconf, reason = "GDM uses dconf as its GSettings backend and session launcher" },
      ],
    },
    config = {
      setup_args = [
        "--buildtype=release",
        "--libdir=/usr/lib",
        # Merged-usr: /usr/sbin is a symlink to bin, so send the daemon there.
        "--sbindir=/usr/bin",
        "-Dx11-support=false",
        "-Dplymouth=disabled",
        "-Dselinux=disabled",
        "-Dlibaudit=disabled",
        "-Ddefault-pam-config=none",
      ],
      # gdm installs a stock /etc/gdm/custom.conf; drop it so the one shipped in
      # the gnome runtime tree (with WaylandEnable + automatic login) is the sole
      # provider and the rootfs merge does not conflict on it.
      post_install = {
        name = "drop_default_custom_conf",
        run_as = "root",
        argv = ["/bin/sh", "-ec", "rm -f /etc/gdm/custom.conf"],
      },
    },
    inputs = {
      source = pkgs.gdm_src,
    },
  }
  in

  {
    include [
      gdm_src,
      gdm,
    ],
  }
