let recipe = import "../recipe-lib.ncl" in
# gdk-pixbuf -- image loading for GTK4. PNG/JPEG loaders (libpng/libjpeg-turbo);
# tiff off (no libtiff); glycin off (a Rust loader -- avoid Rust in this tier).
# Configure version and hash through `pkgs.gdk_pixbuf_src`.
let branch = recipe.version_prefix 2 in

fun pkgs =>
  let gdk_pixbuf_src = {
    nvchecker = {
      source = "git",
      git = "https://gitlab.gnome.org/GNOME/gdk-pixbuf.git",
      include_regex = "\\d+\\.(?!9\\d\\.)\\d*[02468]\\.\\d+",
    },
    version | default = "2.44.8",
    name = "gdk-pixbuf-src-%{version}",
    tag = "Source",
    object_hash | default = "919f529512961a12e81cd4b4b466a48c3933469e7f9a310c6513cd4fb252ba3c",
    origin = {
      tag = "Http",
      url = "https://download.gnome.org/sources/gdk-pixbuf/%{branch version}/gdk-pixbuf-%{version}.tar.xz",
    },
  }
  in

  let gdk_pixbuf = {
    name = "gdk-pixbuf-%{inputs.source.version}",
    tag = "Meson",
    deps = {
      build = [
        pkgs.glib,
        pkgs.libpng,
        pkgs.libjpeg_turbo,
        pkgs.shared_mime_info,
        pkgs.gobject_introspection,
      ],
      runtime = [
        pkgs.c_runtime,
        pkgs.glib,
        pkgs.libpng,
        pkgs.libjpeg_turbo,
      ],
      runtime_justified = [
        { package = pkgs.shared_mime_info, reason = "GIO MIME sniffing reads the shared MIME database" },
      ],
    },
    config = {
      setup_args = [
        "--buildtype=release",
        "--libdir=/usr/lib",
        "-Dintrospection=enabled",
        "-Dpng=enabled",
        "-Djpeg=enabled",
        "-Dtiff=disabled",
        "-Dglycin=disabled",
        "-Dthumbnailer=disabled",
        "-Dman=false",
        "-Dtests=false",
        "-Ddocumentation=false",
        "-Dgtk_doc=false",
      ],
    },
    inputs = {
      source = pkgs.gdk_pixbuf_src,
    },
  }
  in

  {
    include [
      gdk_pixbuf_src,
      gdk_pixbuf,
    ],
  }
