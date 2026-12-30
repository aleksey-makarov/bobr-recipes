let recipe = import "../../recipe-lib.ncl" in
# AGENTS: GNOME Shell imports gi://Gly for background images. Install
# the typelib and raster/SVG loaders; they run under bubblewrap.
#
# glycin is a Rust (Cargo workspace) project driven by Meson; its crates are
# vendored offline via `cargo.ncl` + the `Bundle` builder. The public source and
# vendored-crates recipes are a coupled pair: a version update must replace both
# so the offline dependency set matches the Cargo.lock shipped by the selected
# source.
let cargo = import "../../cargo.ncl" in

let series = recipe.version_prefix 2 in

fun pkgs =>
  let matching_version = cargo.matching_version "glycin" in

  let glycin_src = {
    nvchecker = {
      source = "git",
      git = "https://gitlab.gnome.org/GNOME/glycin.git",
      include_regex = "\\d+(?:\\.\\d+)+",
    },
    version | default = "2.2.6",
    name = "glycin-src-%{version}",
    tag = "Source",
    object_hash
      | default
      = "6a114aa1117ec2d7bd578c8cefd235d993304dedfd1a62575dc31be9a146b791",
    origin = {
      tag = "Http",
      url = "https://download.gnome.org/sources/glycin/%{series version}/glycin-%{version}.tar.xz",
    },
  }
  in

  let glycin_crates = {
    version | default = "2.2.6",
    cargo_lock | default = import "Cargo.lock" as 'Toml,
    name = "glycin-crates-%{version}",
    tag = "Bundle",
    config = {},
    inputs = cargo.vendor_inputs cargo_lock,
  }
  in

  # Unpack each bundled `.crate` into a cargo `vendor/` tree and point cargo at
  # it offline. Runs before `meson setup`; cargo (invoked by meson from
  # `$BOBR_BUILD_DIR/build`) discovers `$BOBR_BUILD_DIR/.cargo/config.toml` by
  # walking up from its working directory.
  let vendor_crates_step = {
    name = "bobr_vendor_crates",
    run_as = "build-user",
    cwd = "@{build}",
    argv = [
      "/bin/sh",
      "-ec",
      m%%"
        vendor="$BOBR_BUILD_DIR/vendor"
        mkdir -p "$vendor"
        for crate in "@{crates}"/*; do
          tmp="$(mktemp -d)"
          tar -C "$tmp" -xf "$crate"
          top="$(ls "$tmp")"
          mv "$tmp/$top" "$vendor/$top"
          rmdir "$tmp"
          sha="$(sha256sum "$crate" | cut -d' ' -f1)"
          printf '{"files":{},"package":"%s"}' "$sha" > "$vendor/$top/.cargo-checksum.json"
        done
        mkdir -p "$BOBR_BUILD_DIR/.cargo"
        cat > "$BOBR_BUILD_DIR/.cargo/config.toml" <<EOF
        [source.crates-io]
        replace-with = "vendored-sources"

        [source.vendored-sources]
        directory = "$vendor"

        [net]
        offline = true
        EOF
      "%%,
    ],
  }
  in

  let glycin = {
    name = "glycin-%{matching_version inputs.source.version inputs.crates.version}",
    tag = "Meson",
    deps = {
      build = [
        pkgs.glib,
        pkgs.fontconfig,
        pkgs.libseccomp,
        pkgs.rust_bin,
        pkgs.gobject_introspection,
        pkgs.gettext,
        pkgs.librsvg,
        pkgs.cairo,
      ],
      runtime = [
        pkgs.c_runtime,
        pkgs.librsvg,
        pkgs.cairo,
        pkgs.glib,
        pkgs.fontconfig,
        pkgs.libseccomp,
      ],
      runtime_justified = [
        { package = pkgs.bubblewrap, reason = "Glycin spawns bwrap to sandbox external image loaders" },
      ],
    },
    config = {
      setup_args = [
        "--buildtype=release",
        "--libdir=/usr/lib",
        "-Dprofile=release",
        "-Dlto=false",
        "-Dlibglycin=true",
        "-Dlibglycin-gtk4=false",
        "-Dglycin-loaders=true",
        "-Dloaders=glycin-image-rs,glycin-svg",
        "-Dglycin-thumbnailer=false",
        "-Dintrospection=true",
        "-Dvapi=false",
        "-Dtests=false",
        "-Dcapi_docs=false",
        "-Dpython_tests=false",
      ],
      pre_configure = [vendor_crates_step, cargo.verify_lock_step],
    },
    inputs = {
      source = pkgs.glycin_src,
      crates = pkgs.glycin_crates,
    },
  }
  in

  {
    include [
      glycin_src,
      glycin_crates,
      glycin,
    ],
  }
