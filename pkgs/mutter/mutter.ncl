# mutter -- GNOME's Wayland compositor / display server (and libmutter, which
# gnome-shell links later). Built Wayland-only: Xwayland, remote desktop /
# screencast (pipewire), gnome-desktop, libwacom, sound (libcanberra), startup
# notification and the profiler are all off, which drops those dependencies.
# The native KMS backend (via logind + udev, EGL/GLES2 from mesa) is on. gvdb is
# a bundled meson subproject, so it needs no recipe.
let recipe = import "../../recipe-lib.ncl" in
let series = recipe.version_prefix 1 in

fun pkgs =>
  let mutter_src = {
    nvchecker = {
      source = "git",
      git = "https://gitlab.gnome.org/GNOME/mutter.git",
      include_regex = "\\d+(?:\\.\\d+)+",
    },
    version | default = "51.2",
    name = "mutter-src-%{version}",
    tag = "Source",
    object_hash | default = "6dbdcb65e7ee8b7821ca97875347d804ba9207720169eba307a321f025181b3d",
    origin = {
      tag = "Http",
      url = "https://download.gnome.org/sources/mutter/%{series version}/mutter-%{version}.tar.xz",
    },
  }
  in

  let mutter = {
    name = "mutter-%{inputs.source.version}",
    tag = "Meson",
    deps = {
      build = [
        # mutter renders its man pages from reStructuredText via docutils' rst2man.
        pkgs.docutils,
        pkgs.glib,
        pkgs.gsettings_desktop_schemas,
        pkgs.graphene,
        pkgs.pixman,
        pkgs.cairo,
        pkgs.pango,
        pkgs.harfbuzz,
        pkgs.fribidi,
        pkgs.libxkbcommon,
        pkgs.at_spi2_core,
        pkgs.colord,
        pkgs.lcms2,
        pkgs.libei,
        pkgs.libdisplay_info,
        pkgs.libdrm,
        pkgs.libinput,
        pkgs.wayland,
        pkgs.wayland_protocols,
        pkgs.mesa_guest,
        pkgs.systemd_dev,
        pkgs.libgudev,
        pkgs.gobject_introspection,
        pkgs.gettext,
        # Build-only: provides the `cvt` program the native backend runs to
        # generate its default-modes table (the library itself is not linked).
        pkgs.libxcvt,
      ],
      runtime = [
        pkgs.c_runtime,
        pkgs.glib,
        pkgs.graphene,
        pkgs.pixman,
        pkgs.cairo,
        pkgs.pango,
        pkgs.harfbuzz,
        pkgs.fribidi,
        pkgs.libxkbcommon,
        pkgs.at_spi2_core,
        pkgs.colord,
        pkgs.lcms2,
        pkgs.libei,
        pkgs.libdisplay_info,
        pkgs.libdrm,
        pkgs.libinput,
        pkgs.wayland,
        pkgs.mesa_guest,
        pkgs.systemd_libs,
        pkgs.libgudev,
      ],
      runtime_justified = [
        { package = pkgs.gsettings_desktop_schemas, reason = "Mutter reads org.gnome.desktop GSettings schemas" },
      ],
    },
    config = {
      setup_args = [
        "--buildtype=release",
        "--libdir=/usr/lib",
        # Wayland-only: drop X11 and the optional subsystems and their deps.
        "-Dxwayland=false",
        "-Dremote_desktop=false",
        "-Dlibgnome_desktop=false",
        "-Dsound_player=false",
        "-Dlibwacom=false",
        "-Dstartup_notification=false",
        "-Dprofiler=false",
        "-Ddevkit=disabled",
        "-Dbash_completion=false",
        # AGENTS: Mutter 51 requires logind and udev for native KMS.
        # Use GLES2 + EGL for the virgl guest, not desktop GL/GLX.
        "-Dopengl=false",
        "-Dgles2=true",
        "-Degl=true",
        # Needed downstream (gnome-shell) / keep.
        "-Dintrospection=true",
        "-Dfonts=true",
        "-Ddocs=false",
        # No tests.
        "-Dtests=disabled",
        "-Dcogl_tests=false",
        "-Dclutter_tests=false",
        "-Dmutter_tests=false",
        "-Dinstalled_tests=false",
      ],
    },
    inputs = {
      source = pkgs.mutter_src,
      # AGENTS: Since Mutter 1019a4a8 the clipboard session is unconditional
      # but its selection source is still gated on remote_desktop.
      patch_clipboard = {
        name = "mutter-clipboard-selection-patch",
        tag = "Source",
        object_hash = import "clipboard-selection.patch.fsobj-hash" as 'Text,
        origin = {
          tag = "RecipePath",
          path = "pkgs/mutter/clipboard-selection.patch",
        },
      },
    },
  }
  in

  {
    include [
      mutter_src,
      mutter,
    ],
  }
