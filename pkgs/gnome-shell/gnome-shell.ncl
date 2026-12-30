let recipe = import "../../recipe-lib.ncl" in
# gnome-shell -- the GNOME desktop shell: the mutter-based compositor session UI
# that gjs runs. Meson build. Links libmutter (compositor), libgjs (JS engine),
# gtk4, gcr-4, gnome-desktop-4, polkit-agent-1, evolution-data-server
# (libecal/libedataserver, for the clock/calendar) and at-spi2-core.
# NetworkManager and systemd integration are enabled. Leave the optional
# camera monitor, portal helper, extension tool, man pages and tests off.
# Configure version and hash through `pkgs.gnome_shell_src`.
let series = recipe.version_prefix 1 in

fun pkgs =>
  let gnome_shell_src = {
    nvchecker = {
      source = "git",
      git = "https://gitlab.gnome.org/GNOME/gnome-shell.git",
      include_regex = "\\d+(?:\\.\\d+)+",
    },
    version | default = "51.2",
    name = "gnome-shell-src-%{version}",
    tag = "Source",
    object_hash | default = "70c9439d8f1956acafa92e301c3d95f4f113757db2c1273561d046d2eb5f5399",
    origin = {
      tag = "Http",
      url = "https://download.gnome.org/sources/gnome-shell/%{series version}/gnome-shell-%{version}.tar.xz",
    },
  }
  in

  let gnome_shell = {
    name = "gnome-shell-%{inputs.source.version}",
    tag = "Meson",
    deps = {
      build = [
        pkgs.mutter,
        pkgs.gjs,
        pkgs.gtk4,
        pkgs.gcr,
        pkgs.gnome_desktop,
        pkgs.polkit,
        pkgs.evolution_data_server,
        pkgs.at_spi2_core,
        pkgs.pango,
        pkgs.gdk_pixbuf,
        pkgs.glycin,
        pkgs.librsvg,
        pkgs.libxml2,
        pkgs.gsettings_desktop_schemas,
        pkgs.pulseaudio,
        pkgs.networkmanager,
        pkgs.libnma,
        pkgs.systemd_dev,
        pkgs.gobject_introspection,
        pkgs.gettext,
        pkgs.python,
      ],
      runtime = [
        pkgs.c_runtime,
        pkgs.glib,
        pkgs.mutter,
        pkgs.gjs,
        pkgs.gtk4,
        pkgs.gcr,
        pkgs.gnome_desktop,
        pkgs.polkit,
        pkgs.evolution_data_server,
        pkgs.at_spi2_core,
        pkgs.pango,
        pkgs.gdk_pixbuf,
        pkgs.pulseaudio,
        pkgs.networkmanager,
        pkgs.systemd_libs,
        pkgs.librsvg,
      ],
      runtime_justified = [
        { package = pkgs.gsettings_desktop_schemas, reason = "GNOME Shell reads org.gnome.desktop schemas" },
        { package = pkgs.libnma, reason = "the network indicator loads the NMA4 GI namespace" },
        # AGENTS: background.js imports gi://Gly; libst links librsvg directly.
        { package = pkgs.glycin, reason = "GNOME Shell imports the Gly namespace for background images" },
        # AGENTS: extensionDownloader.js imports gi://GnomeAutoar.
        { package = pkgs.gnome_autoar, reason = "GNOME Shell imports GnomeAutoar to extract extension archives" },
        # Icon themes the shell renders with (ldd cannot see them): hicolor is
        # the freedesktop fallback, Adwaita the GNOME default. They live here,
        # not on gtk4, because adwaita-icon-theme build-depends on gtk4
        # (gtk4-update-icon-cache) -- a gtk4 runtime dep on it would be a cycle.
        { package = pkgs.adwaita_icon_theme, reason = "GNOME Shell renders the default Adwaita icon theme" },
        { package = pkgs.hicolor_icon_theme, reason = "GNOME Shell needs the freedesktop fallback icon theme" },
      ],
    },
    config = {
      setup_args = [
        "--buildtype=release",
        "--libdir=/usr/lib",
        "-Dcamera_monitor=false",
        "-Dnetworkmanager=true",
        "-Dportal_helper=false",
        "-Dextensions_tool=false",
        "-Dman=false",
        "-Dtests=false",
        "-Dgtk_doc=false",
        "-Dsystemd=true",
      ],
    },
    inputs = {
      source = pkgs.gnome_shell_src,
    },
  }
  in

  {
    include [
      gnome_shell_src,
      gnome_shell,
    ],
  }
