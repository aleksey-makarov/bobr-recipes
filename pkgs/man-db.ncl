fun pkgs =>
  # Configure version and hash through pkgs.man_db_src.
  let man_db_src = {
    nvchecker = {
      source = "git",
      git = "https://gitlab.com/man-db/man-db.git",
      include_regex = "\\d+(?:\\.\\d+)+",
    },
    version | default = "2.13.3",
    name = "man-db-src-%{version}",
    tag = "Source",
    object_hash | default = "7c10ac705433c740af91264fc29eee471090ead63a408541ab9736284a8c9deb",
    origin = {
      tag = "Http",
      url = [
        "https://download.savannah.gnu.org/releases/man-db/man-db-%{version}.tar.xz",
        "https://deb.debian.org/debian/pool/main/m/man-db/man-db_%{version}.orig.tar.xz",
        "https://tarballs.nixos.org/sha256/%{object_hash}",
      ],
    },
  }
  in

  let man_db = {
    name = "man-db-%{inputs.source.version}",
    tag = "Autotools",
    deps = {
      build = [
        pkgs.pkgconf,
        pkgs.gdbm,
        pkgs.groff,
        pkgs.libpipeline,
        # configure probes PATH for `col` (util-linux) and bakes its path into
        # PROG_COL. Without it PROG_COL is empty, and at runtime mandb's stray-cat
        # pass calls pipecmd_new_argstr("") -> libpipeline aborts with "badly
        # formed configuration directive: ''", failing man-db.service. col is
        # already present at runtime; it was only missing from the build root.
        pkgs.util_linux,
      ],
      runtime = [
        pkgs.c_runtime,
        pkgs.gdbm,
        pkgs.libpipeline,
      ],
      runtime_justified = [
        { package = pkgs.groff, reason = "man executes groff or nroff to format manual pages" },
      ],
    },
    config = {
      configure_args = [
        "--docdir=/usr/share/doc/man-db-%{inputs.source.version}",
        "--sysconfdir=/etc",
        "--sbindir=/usr/bin",
        "--disable-setuid",
        "--enable-cache-owner=bin",
        "--with-systemdsystemunitdir=/usr/lib/systemd/system",
        "--with-systemdtmpfilesdir=/usr/lib/tmpfiles.d",
        "--with-browser=/usr/bin/lynx",
        "--with-vgrind=/usr/bin/vgrind",
        "--with-grap=/usr/bin/grap",
      ],
    },
    inputs = {
      source = pkgs.man_db_src,
    },
  }
  in

  {
    include [
      man_db,
      man_db_src,
    ],
  }
