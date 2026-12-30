# polkit -- the system authorization framework. gnome-shell links its
# polkit-agent-1 library (the in-session authentication agent) and talks to
# polkitd. Meson build. Rule evaluation uses the duktape JS engine (polkit
# dropped mozjs). Session tracking via logind (libsystemd), authentication via
# PAM. Docs/tests/examples/man are off. Upstream ships no release tarball, so we
# take the static GitHub archive; the meson project version is hardcoded, so the
# archive (no git metadata) builds fine.
# Configure version and hash through `pkgs.polkit_src`.
fun pkgs =>
  let polkit_src = {
    nvchecker = {
      source = "git",
      git = "https://github.com/polkit-org/polkit.git",
      include_regex = "\\d+(?:\\.\\d+)*",
    },
    version | default = "128",
    name = "polkit-src-%{version}",
    tag = "Source",
    object_hash | default = "6edb06bf1448e49e428f9597a97af6a05d62146dd0b58f86eeaebcee3f5ecfaa",
    origin = {
      tag = "Http",
      url = "https://github.com/polkit-org/polkit/archive/refs/tags/%{version}.tar.gz",
    },
  }
  in

  let polkit = {
    name = "polkit-%{inputs.source.version}",
    tag = "Meson",
    deps = {
      build = [
        pkgs.glib,
        pkgs.expat,
        pkgs.dbus,
        pkgs.duktape,
        pkgs.linux_pam,
        pkgs.systemd_dev,
        pkgs.gobject_introspection,
        pkgs.gettext,
        pkgs.perl,
      ],
      runtime = [
        pkgs.c_runtime,
        pkgs.glib,
        pkgs.expat,
        pkgs.duktape,
        pkgs.linux_pam,
        pkgs.systemd_libs,
      ],
      runtime_justified = [
        { package = pkgs.dbus, reason = "polkitd provides its authorization service over D-Bus" },
      ],
    },
    config = {
      setup_args = [
        "--buildtype=release",
        "--libdir=/usr/lib",
        "--sbindir=/usr/bin",
        "-Dsession_tracking=logind",
        "-Dauthfw=pam",
        "-Dexamples=false",
        "-Dtests=false",
        "-Dman=false",
        "-Dgtk_doc=false",
      ],
    },
    inputs = {
      source = pkgs.polkit_src,
    },
  }
  in

  {
    include [
      polkit_src,
      polkit,
    ],
  }
