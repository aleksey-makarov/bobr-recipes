# accountsservice -- D-Bus service (org.freedesktop.Accounts) for querying and
# manipulating user accounts. gnome-shell loads its AccountsService-1.0 typelib
# at startup (user menu / lock screen), and gdm links libaccountsservice, so it
# is a hard dependency of the GNOME session. Meson build; introspection is on
# (that is what produces the typelib gnome-shell needs), vala bindings and docs
# are off. Session tracking via systemd-logind (elogind off).
# Configure version and hash through `pkgs.accountsservice_src`.
fun pkgs =>
  let accountsservice_src = {
    nvchecker = {
      source = "git",
      git = "https://gitlab.freedesktop.org/accountsservice/accountsservice.git",
      include_regex = "\\d+(?:\\.\\d+)+",
    },
    version | default = "26.27.3",
    name = "accountsservice-src-%{version}",
    tag = "Source",
    object_hash | default = "11de07bcd499c2277f78a6fc830d1437654f3397cc7bbed19c28b3818435ba38",
    origin = {
      tag = "Http",
      url = "https://gitlab.freedesktop.org/accountsservice/accountsservice/-/archive/%{version}/accountsservice-%{version}.tar.gz",
    },
  }
  in

  let accountsservice = {
    name = "accountsservice-%{inputs.source.version}",
    tag = "Meson",
    deps = {
      build = [
        pkgs.glib,
        pkgs.json_c,
        pkgs.polkit,
        pkgs.dbus,
        pkgs.systemd_dev,
        pkgs.libxcrypt,
        pkgs.gobject_introspection,
        pkgs.python,
        pkgs.gettext,
        pkgs.pkgconf,
      ],
      runtime = [
        pkgs.c_runtime,
        pkgs.glib,
        pkgs.json_c,
        pkgs.polkit,
        pkgs.systemd_libs,
        pkgs.libxcrypt,
      ],
      runtime_justified = [
        { package = pkgs.dbus, reason = "AccountsService provides a service on the system D-Bus" },
      ],
    },
    config = {
      # The builder strips the archive directory used by generate-version.sh.
      pre_configure = {
        name = "set_release_version",
        run_as = "build-user",
        argv = [
          "/bin/sh",
          "-ec",
          m%"
            printf '%s\n' "$1" > VERSION
            sed -i "s/^  version: run_command.*/  version: files('VERSION'),/" meson.build
          "%,
          "set_release_version",
          inputs.source.version,
        ],
      },
      setup_args = [
        "--buildtype=release",
        "--libdir=/usr/lib",
        "-Dvapi=false",
        "-Dtests=false",
      ],
    },
    inputs = {
      source = pkgs.accountsservice_src,
    },
  }
  in

  {
    include [
      accountsservice_src,
      accountsservice,
    ],
  }
