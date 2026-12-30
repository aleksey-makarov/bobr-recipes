let br = import "../build-rootfs.ncl" in

fun pkgs =>
  let autoconf_src = {
    nvchecker = {
      source = "regex",
      url = "https://ftp.gnu.org/gnu/autoconf/",
      regex = "(?<![\\w.-])autoconf-(\\d+(?:\\.\\d+)+)\\.tar\\.(?:gz|bz2|xz)",
    },
    version | default = "2.73",
    name = "autoconf-src-%{version}",
    tag = "Source",
    object_hash | default = "9fd672b1c8425fac2fa67fa0477b990987268b90ff36d5f016dae57be0d6b52e",
    origin = {
      tag = "Http",
      url = [
        "https://ftp.gnu.org/gnu/autoconf/autoconf-%{version}.tar.xz",
        "https://mirrors.kernel.org/gnu/autoconf/autoconf-%{version}.tar.xz",
      ],
    },
  }
  in

  # Deps-derived build rootfs, replacing the curated system_rootfs_2: the native
  # toolchain plus perl (autoconf's scripts) and m4 (its macro processor).
  # autoconf is a default Autotools build dep but not a native-toolchain member,
  # so nothing in this closure pulls autoconf back in -- no gen1 substitution
  # needed (unlike bzip2/xz).
  let autoconf_build_rootfs =
    br.build_rootfs_closure
      pkgs
      "autoconf-build-rootfs"
      (br.native_build_deps pkgs @ [pkgs.perl, pkgs.m4])
  in

  let autoconf = {
    name = "autoconf-%{inputs.source.version}",
    tag = "AutotoolsStageRootfs",
    deps = {
      build = [],
      runtime = [
        # Autoconf's installed frontends are Perl programs. autom4te and
        # autoupdate execute GNU M4, and autom4te probes it through grep.
        pkgs.perl,
      ],
      runtime_justified = [
        { package = pkgs.m4, reason = "autom4te and autoupdate execute GNU M4" },
        { package = pkgs.grep, reason = "autom4te probes the external M4 executable through grep" },
      ],
    },
    config = {},
    inputs = {
      _rootfs = autoconf_build_rootfs,
      source = pkgs.autoconf_src,
    },
  }
  in

  {
    include [
      autoconf_src,
      autoconf,
    ],
  }
