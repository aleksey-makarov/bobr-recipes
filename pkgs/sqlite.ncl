# SQLite (autoconf amalgamation). Needed by colord (it requires sqlite3 at
# configure even with the daemon off). Library only -- CLI readline off, no
# other deps. SQLite's tarball URL embeds the release year and a packed version
# number X YY ZZ 00 (e.g. 3.54.1 -> 3540100). Configure version, release year,
# and hash through `pkgs.sqlite_src`.
let pad2 = fun s => if std.string.length s == 1 then "0%{s}" else s in
let autoconf_num = fun version =>
  let p = std.string.split "." version in
  "%{std.array.at 0 p}%{pad2 (std.array.at 1 p)}%{pad2 (std.array.at 2 p)}00"
in

fun pkgs =>
  let sqlite_src = {
    version | default = "3.54.1",
    release_year | default = "2026",
    name = "sqlite-src-%{version}",
    tag = "Source",
    object_hash | default = "926ef8d3eab93fbf6e06011901273eec076b25594a4e1cdadd50c987f4f6d64e",
    origin = {
      tag = "Http",
      url = "https://www.sqlite.org/%{release_year}/sqlite-autoconf-%{autoconf_num version}.tar.gz",
    },
  }
  in

  let sqlite = {
    name = "sqlite-%{inputs.source.version}",
    tag = "Autotools",
    deps = {
      build = [
        pkgs.zlib,
      ],
      runtime = [
        pkgs.c_runtime,
        pkgs.zlib,
      ],
    },
    config = {
      configure_args = [
        "--disable-static",
        "--disable-readline",
      ],
    },
    inputs = {
      source = pkgs.sqlite_src,
    },
  }
  in

  {
    include [
      sqlite_src,
      sqlite,
    ],
  }
