fun pkgs =>
  let rsync_src = {
    # AGENTS: Since 3.5.1 the release signing key has changed; verify its
    # fingerprint against https://rsync.samba.org/download.html.
    version | default = "3.5.2",
    name = "rsync-src-%{version}",
    tag = "Source",
    object_hash | default = "a10d591825251e070f74c98df3daad195def4ed81b4a2de16169026aea33f6c8",
    origin = {
      tag = "Http",
      url = "https://download.samba.org/pub/rsync/src/rsync-%{version}.tar.gz",
    },
  }
  in

  let rsync = {
    name = "rsync-%{inputs.source.version}",
    tag = "Autotools",
    deps = {
      # --without-included-zlib links the system zlib, so its headers must be in
      # the build rootfs (system_rootfs_2 provided them; the deps-derived rootfs
      # does not by default).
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
        "--disable-openssl",
        "--disable-xxhash",
        "--disable-zstd",
        "--disable-lz4",
        # AGENTS: IDN is enabled by default and requires libidn2, which
        # is not in the package set.
        "--disable-idn",
        "--without-included-zlib",
      ],
    },
    inputs = {
      source = pkgs.rsync_src,
    },
  }
  in

  {
    include [
      rsync_src,
      rsync,
    ],
  }
