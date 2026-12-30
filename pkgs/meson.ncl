# Meson -- the build system driving most of the desktop stack. It is a Python
# application (invokes ninja at run time), so it lives in the root as an ordinary
# recipe rather than under python/ with the library modules; it still builds via
# the PythonModule tag (setuptools backend). See python/README.txt.
# Configure version and hash through `pkgs.meson_src`.
fun pkgs =>
  let meson_src = {
    nvchecker = {
      source = "git",
      git = "https://github.com/mesonbuild/meson.git",
      include_regex = "\\d+(?:\\.\\d+)+",
    },
    version | default = "1.13.1",
    name = "meson-src-%{version}",
    tag = "Source",
    object_hash | default = "5d9174368bcbd90902a8283311ac28f8d8a4aca7e0a01a8da4d547917add3cf2",
    origin = {
      tag = "Http",
      url = "https://github.com/mesonbuild/meson/releases/download/%{version}/meson-%{version}.tar.gz",
    },
  }
  in

  let meson = {
    name = "meson-%{inputs.source.version}",
    tag = "PythonModule",
    deps = {
      build = [
        pkgs.python_setuptools,
      ],
      runtime = [
        pkgs.python,
      ],
      runtime_justified = [
        { package = pkgs.ninja, reason = "Meson detects and executes Ninja" },
      ],
    },
    config = {
      # pip installs meson's Python package but not its shell completions; drop
      # them in from the source tree (as the old bundled build did).
      post_install = {
        name = "install_shell_completions",
        run_as = "root",
        argv = [
          "/bin/sh",
          "-ec",
          m%"
            install -Dm644 "@{build}/source/data/shell-completions/bash/meson" \
              /usr/share/bash-completion/completions/meson
            install -Dm644 "@{build}/source/data/shell-completions/zsh/_meson" \
              /usr/share/zsh/site-functions/_meson
          "%,
        ],
      },
    },
    inputs = {
      source = pkgs.meson_src,
    },
  }
  in

  {
    include [
      meson_src,
      meson
    ]
  }
