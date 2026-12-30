let recipe = import "../recipe-lib.ncl" in
# gnome-settings-daemon (gsd) -- the session daemon that applies GNOME settings
# (power, color, media keys, peripherals, ...). Needed here for two reasons: it
# installs the org.gnome.settings-daemon.* GSettings schemas that gnome-shell's
# quick-settings code looks up unconditionally at startup (a missing schema
# crashes the shell), and it is a real session service we start under the GNOME
# session. Meson build; the schemas are installed regardless of which plugins are
# enabled, so the plugins that need components we do not ship -- NetworkManager,
# ModemManager (wwan), CUPS, smartcard, USB protection, ALSA, Xwayland/X11 -- are
# all off. The remaining plugins use components we already build (colord, gudev,
# upower, geoclue, libgweather, pulseaudio, polkit, libcanberra, libnotify).
# Configure version and hash through `pkgs.gnome_settings_daemon_src`.
fun pkgs =>
  let series = recipe.version_prefix 1 in

  let gnome_settings_daemon_src = {
    nvchecker = {
      source = "git",
      git = "https://gitlab.gnome.org/GNOME/gnome-settings-daemon.git",
      include_regex = "\\d+(?:\\.\\d+)+",
    },
    version | default = "51.1",
    name = "gnome-settings-daemon-src-%{version}",
    tag = "Source",
    object_hash | default = "e7de8d30ae2d63c7a9a21f8f0247219275cbc1d7f5ed09205e4a47642666f6ae",
    origin = {
      tag = "Http",
      url = "https://download.gnome.org/sources/gnome-settings-daemon/%{series version}/gnome-settings-daemon-%{version}.tar.xz",
    },
  }
  in

  let gnome_settings_daemon = {
    name = "gnome-settings-daemon-%{inputs.source.version}",
    tag = "Meson",
    deps = {
      build = [
        pkgs.glib,
        pkgs.gnome_desktop,
        pkgs.libgweather,
        pkgs.geocode_glib,
        pkgs.libcanberra,
        pkgs.libnotify,
        pkgs.geoclue,
        pkgs.pulseaudio,
        pkgs.alsa_lib,
        pkgs.networkmanager,
        pkgs.polkit,
        pkgs.upower,
        pkgs.colord,
        pkgs.libgudev,
        pkgs.gsettings_desktop_schemas,
        pkgs.systemd_dev,
        pkgs.dbus,
        pkgs.gobject_introspection,
        pkgs.python,
        pkgs.perl,
        pkgs.gettext,
        pkgs.pkgconf,
      ],
      runtime = [
        pkgs.c_runtime,
        pkgs.glib,
        pkgs.gnome_desktop,
        pkgs.libgweather,
        pkgs.geocode_glib,
        pkgs.libcanberra,
        pkgs.libnotify,
        pkgs.geoclue,
        pkgs.pulseaudio,
        pkgs.alsa_lib,
        pkgs.networkmanager,
        pkgs.polkit,
        pkgs.upower,
        pkgs.colord,
        pkgs.libgudev,
        pkgs.systemd_libs,
      ],
      runtime_justified = [
        { package = pkgs.gsettings_desktop_schemas, reason = "settings plugins read org.gnome.desktop schemas" },
        { package = pkgs.dbus, reason = "GNOME settings plugins expose and consume D-Bus services" },
      ],
    },
    config = {
      setup_args = [
        "--buildtype=release",
        "--libdir=/usr/lib",
        "-Dcups=false",
        "-Dsmartcard=false",
        "-Dusb-protection=false",
        "-Dwwan=false",
        "-Dxwayland=false",
      ],
    },
    inputs = {
      source = pkgs.gnome_settings_daemon_src,
    },
  }
  in

  {
    include [
      gnome_settings_daemon_src,
      gnome_settings_daemon,
    ],
  }
