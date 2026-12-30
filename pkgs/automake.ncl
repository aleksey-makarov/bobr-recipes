fun pkgs =>
  # Configure version and hash through pkgs.automake_src.
  let automake_src = {
    nvchecker = {
      source = "regex",
      url = "https://ftp.gnu.org/gnu/automake/",
      regex = "(?<![\\w.-])automake-(\\d+(?:\\.\\d+)+)\\.tar\\.(?:gz|bz2|xz)",
    },
    version | default = "1.20",
    name = "automake-src-%{version}",
    tag = "Source",
    object_hash | default = "f6f34dad4cbe395715762b0710f7c511e39bd5cf777e6b95818ccbecf7714248",
    origin = {
      tag = "Http",
      url = [
        "https://ftp.gnu.org/gnu/automake/automake-%{version}.tar.xz",
        "https://mirrors.kernel.org/gnu/automake/automake-%{version}.tar.xz",
      ],
    },
  }
  in

  let automake = {
    name = "automake-%{inputs.source.version}",
    tag = "Autotools",
    deps = {
      build = [],
      runtime = [
        pkgs.perl,
      ],
      runtime_justified = [
        { package = pkgs.autoconf, reason = "aclocal executes autom4te and automake executes autoconf" },
      ],
    },
    config = {
      configure_args = [
        "--docdir=/usr/share/doc/automake-%{inputs.source.version}",
      ],
    },
    inputs = {
      source = pkgs.automake_src,
    },
  }
  in

  {
    include [
      automake,
      automake_src,
    ],
  }
