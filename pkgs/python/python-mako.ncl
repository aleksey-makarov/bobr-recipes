# Mako -- templating engine used by gobject-introspection's g-ir-scanner.
# setuptools backend, MarkupSafe at runtime. Build-only module.
fun pkgs =>
  let python_mako_src = {
    nvchecker = {
      source = "pypi",
      pypi = "mako",
    },
    version | default = "1.4.3",
    name = "python-mako-src-%{version}",
    tag = "Source",
    object_hash | default = "cd6537fe88d5fec315c55c2f8529bc4ce7a9a352ad7db3eeaa6a66e2dd4ec37a",
    origin = {
      tag = "Http",
      url = "https://files.pythonhosted.org/packages/source/M/Mako/mako-%{version}.tar.gz",
    },
  }
  in

  let python_mako = {
    name = "python-mako-%{inputs.source.version}",
    tag = "PythonModule",
    deps = {
      build = [
        pkgs.python_setuptools,
      ],
      runtime = [
        pkgs.python,
      ],
      runtime_justified = [
        { package = pkgs.python_markupsafe, reason = "Mako imports MarkupSafe" },
      ],
    },
    config = {},
    inputs = {
      source = pkgs.python_mako_src,
    },
  }
  in

  { include [python_mako_src, python_mako] }
