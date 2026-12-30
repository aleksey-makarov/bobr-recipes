let recipe = import "../recipe-lib.ncl" in

fun pkgs =>
  let systemd_src = {
    nvchecker = {
      source = "git",
      git = "https://github.com/systemd/systemd.git",
      include_regex = "v\\d+(?:\\.\\d+)*",
      prefix = "v",
    },
    version | default = "263",
    name = "systemd-src-%{version}",
    tag = "Source",
    object_hash | default = "0749f85aab882f95d0125077682276e4b3553af9e818ac10a8e16844f46c6851",
    origin = {
      tag = "Http",
      url = "https://github.com/systemd/systemd/archive/v%{version}/systemd-%{version}.tar.gz",
    },
  }
  in

  let systemd = {
    name = "systemd-%{inputs.source.version}",
    tag = "Meson",
    deps = {
      build = [
        pkgs.attr,
        pkgs.acl,
        pkgs.docbook_xml,
        pkgs.docbook_xsl,
        pkgs.gperf,
        pkgs.kmod,
        pkgs.libxcrypt,
        pkgs.libxslt,
        pkgs.linux_pam,
        pkgs.openssl,
        pkgs.util_linux,
        # systemd's meson build renders templated sources with Jinja2 (no longer
        # bundled into the interpreter).
        pkgs.python_jinja2,
        pkgs.python_lxml,
      ],
      runtime = [
        pkgs.c_runtime,
      ],
      runtime_justified = [
        { package = pkgs.acl_libs, reason = "systemd utilities load libacl.so.1 dynamically" },
        { package = pkgs.libxcrypt_libs, reason = "systemd loads libcrypt for password hashing" },
        # AGENTS: pam_systemd.so loads libpam.so.0 via dlopen.
        { package = pkgs.linux_pam_libs, reason = "pam_systemd loads libpam.so.0 dynamically" },
        { package = pkgs.openssl_libs, reason = "systemd loads OpenSSL dynamically through libsystemd-shared" },
        { package = pkgs.util_linux_libs, reason = "PID 1 and udev load libmount and libblkid dynamically" },
        # udevd's kmod builtin (module autoloading by modalias) links libkmod.
        { package = pkgs.kmod_libs, reason = "udev and PID 1 load libkmod.so.2 dynamically" },
      ],
    },
    config = {
      env = {
        XML_CATALOG_FILES = "/usr/share/xml/docbook/catalog.xml /usr/share/xml/docbook-xsl/catalog.xml",
      },
      pre_configure = {
        name = "patch_udev_rules",
        run_as = "build-user",
        argv = [
          "/bin/sh",
          "-ec",
          m%"
            sed -e 's/GROUP="render"/GROUP="video"/' \
                -e 's/GROUP="sgx", //' \
                -i rules.d/50-udev-default.rules.in
          "%,
        ],
      },
      setup_args = [
        "--buildtype=release",
        "--libdir=/usr/lib",
        # Enable the kmod integration (udev module autoloading by modalias via
        # the kmod builtin + 80-drivers.rules). Required, not auto: fail loudly
        # if libkmod is ever not found rather than silently shipping a udev
        # that cannot load modules.
        "-Dkmod=enabled",
        "-Ddefault-dnssec=no",
        "-Dfirstboot=false",
        "-Dinstall-tests=false",
        "-Dldconfig=false",
        "-Drpmmacrosdir=no",
        "-Dhomed=disabled",
        "-Duserdb=false",
        "-Dman=enabled",
        "-Dmode=release",
        # Build pam_systemd.so so logind registers a session at login (requires
        # linux-pam). Let systemd install its own /etc/pam.d/systemd-user (used
        # by user@.service); the login/system-auth stacks come from
        # system-runtime-files.
        "-Dpam=enabled",
        "-Dpamconfdir=/etc/pam.d",
        "-Ddev-kvm-mode=0660",
        "-Dnobody-group=nogroup",
        "-Dsysupdate=disabled",
        "-Dukify=disabled",
        "-Ddocdir=/usr/share/doc/systemd-%{inputs.source.version}",
      ],
      post_install = {
        name = "install_machine_id_and_symlinks",
        run_as = "root",
        argv = [
          "/bin/sh",
          "-ec",
          m%"
            # Meson silently skips the indices if lxml cannot be imported.
            test -s /usr/share/man/man7/systemd.directives.7
            test -s /usr/share/man/man7/systemd.index.7

            install -vdm755 "/etc"
            # Ship the special "uninitialized" marker rather than an empty file:
            # an empty /etc/machine-id is NOT treated as first boot, but the
            # string "uninitialized" is (machine-id(5)). With a volatile /etc the
            # marker reappears every boot, so systemd re-runs first-boot init --
            # notably presetting units -- on each boot, which is how getty@tty1
            # etc. get enabled per policy (no build-time preset, no hand enable).
            printf 'uninitialized\n' > "/etc/machine-id"

            for shared_lib in /usr/lib/systemd/libsystemd-shared-*.so; do
                [ -e "$shared_lib" ]
                shared_lib_name="$(basename "$shared_lib")"
                ln -sfv "systemd/$shared_lib_name" \
                    "/usr/lib/$shared_lib_name"
            done
          "%,
        ],
      },
    },
    inputs = {
      source = pkgs.systemd_src,
    },
  }
  in

  let systemd_libs =
    recipe.split.libs
      pkgs.systemd
      [
        "usr/lib/libsystemd.so*",
        "usr/lib/libudev.so*",
        "usr/lib/libsystemd-shared-*.so",
        "usr/lib/systemd/libsystemd-shared-*.so",
      ]
    & {
      deps = {
        build = [],
        # libsystemd-shared contains the enabled ACL, kmod, libcrypt, blkid,
        # libmount and OpenSSL implementations. These providers load dynamically,
        # so they do not appear in DT_NEEDED. PAM remains full-package-only:
        # pam_systemd.so, which is not part of this split, is its consumer.
        runtime = [
          pkgs.c_runtime,
        ],
        runtime_justified = [
          { package = pkgs.acl_libs, reason = "libsystemd-shared contains the enabled ACL loader" },
          { package = pkgs.libxcrypt_libs, reason = "libsystemd-shared contains the enabled libcrypt loader" },
          { package = pkgs.openssl_libs, reason = "libsystemd-shared loads libcrypto and libssl dynamically" },
          { package = pkgs.util_linux_libs, reason = "libsystemd-shared loads libblkid and libmount dynamically" },
          { package = pkgs.kmod_libs, reason = "libsystemd-shared contains the enabled kmod loader" },
        ],
      },
    }
  in

  let systemd_dev = {
    name = "systemd-dev-%{inputs.tree.inputs.source.version}",
    tag = "TreeSubset",
    config = {
      "include" = [
        "usr/include/libudev.h",
        "usr/include/systemd/*.h",
        "usr/lib/libsystemd.so*",
        "usr/lib/libudev.so*",
        "usr/lib/libsystemd-shared-*.so",
        "usr/lib/pkgconfig/libsystemd.pc",
        "usr/lib/pkgconfig/libudev.pc",
        # udev.pc lives in share/pkgconfig (pkgconfigdatadir) and exposes the
        # `udevdir` variable that consumers like mutter read at configure time.
        "usr/share/pkgconfig/udev.pc",
        # systemd.pc (also in share/pkgconfig) exposes systemduserunitdir and
        # friends, read at configure time by consumers such as gnome-shell.
        "usr/share/pkgconfig/systemd.pc",
        "usr/lib/systemd/libsystemd-shared-*.so",
      ],
    },
    inputs = {
      tree = pkgs.systemd,
    },
    deps = {
      build = [],
      runtime = [
        pkgs.systemd_libs,
      ],
    },
  }
  in

  {
    include [
      systemd_src,
      systemd,
      systemd_libs,
      systemd_dev,
    ],
  }
