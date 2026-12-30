# ibus -- Intelligent Input Bus. gnome-shell imports its IBus-1.0 typelib at
# startup (the keyboard/input-source machinery), so libibus + that typelib are a
# hard dependency of the GNOME session even when no CJK input method is used.
# Autotools build reduced to the library + introspection + ibus-daemon + the
# Wayland IM bridge: every GUI/toolkit path (gtk2/3/4, panel UI, setup tool,
# appindicator, libnotify), X input module (xim), dconf, and the emoji/unicode
# dictionaries are off. Keep the Wayland backend for GNOME.
# The internal compose table (embedded in libibus as a GResource) is generated
# at build time from a Compose file; upstream reads it from libX11's locale data
# which we do not ship, so we build in-tree and supply a minimal ./Compose via a
# patch (see ibus-compose.patch). gnome-shell needs only the IBus-1.0 typelib.
# Configure version and hash through `pkgs.ibus_src`.
fun pkgs =>
  let ibus_src = {
    nvchecker = {
      source = "git",
      git = "https://github.com/ibus/ibus.git",
      include_regex = "\\d+(?:\\.\\d+)+",
    },
    version | default = "1.5.35",
    name = "ibus-src-%{version}",
    tag = "Source",
    object_hash | default = "a4fe45deae5d751a3587a81deebe59e17962286f71af41675894fa2ab96f59f4",
    origin = {
      tag = "Http",
      url = "https://github.com/ibus/ibus/releases/download/%{version}/ibus-%{version}.tar.gz",
    },
  }
  in

  let ibus = {
    name = "ibus-%{inputs.source.version}",
    tag = "Autotools",
    deps = {
      build = [
        pkgs.glib,
        pkgs.dbus,
        pkgs.iso_codes,
        pkgs.libevdev,
        pkgs.systemd_dev,
        pkgs.xkeyboard_config,
        pkgs.wayland,
        pkgs.wayland_protocols,
        pkgs.libxkbcommon,
        pkgs.gobject_introspection,
        pkgs.vala,
        # g-ir-scanner imports distutils (gone in 3.13); setuptools provides it.
        pkgs.python_setuptools,
        pkgs.python,
        pkgs.gettext,
        pkgs.pkgconf,
      ],
      runtime = [
        pkgs.c_runtime,
        pkgs.glib,
        pkgs.wayland,
        pkgs.libxkbcommon,
      ],
      runtime_justified = [
        { package = pkgs.dbus, reason = "IBus brokers engines and clients over the session D-Bus" },
        { package = pkgs.iso_codes, reason = "IBus reads ISO 639 language data and translations" },
      ],
    },
    config = {
      # In-tree build so gencomposetable finds ./Compose (from the patch).
      in_tree = true,
      # AGENTS: The release tarball ships tools/main.c generated with XIM.
      # Regenerate it with the configured backends to avoid linking Xlib.
      pre_configure = {
        name = "regenerate_ibus_cli",
        run_as = "build-user",
        argv = ["rm", "tools/ibus_vala.stamp"],
      },
      configure_args = [
        "--enable-introspection",
        "--disable-gtk2",
        "--disable-gtk3",
        "--disable-gtk4",
        "--disable-ui",
        "--disable-setup",
        "--disable-xim",
        "--enable-wayland",
        "--disable-dconf",
        "--disable-libnotify",
        "--disable-emoji-dict",
        "--disable-unicode-dict",
        "--disable-vala",
        "--disable-tests",
        "--disable-gtk-doc",
        "--disable-dbus-python-check",
        "--disable-appindicator",
        "--disable-systemd-services",
      ],
    },
    inputs = {
      source = pkgs.ibus_src,
      # Supplies src/Compose for the build-time compose-table generator.
      # Applied by the synthetic builder (input name matches ^patch).
      patch_compose = {
        name = "ibus-compose-patch",
        tag = "Source",
        object_hash = import "ibus-compose.patch.fsobj-hash" as 'Text,
        origin = {
          tag = "RecipePath",
          path = "pkgs/ibus/ibus-compose.patch",
        },
      },
    },
  }
  in

  {
    include [
      ibus_src,
      ibus,
    ],
  }
