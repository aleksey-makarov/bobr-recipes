# PyYAML -- YAML parser. Built as pure Python (PYYAML_FORCE_LIBYAML=0): the build
# rootfs has neither Cython nor libyaml, so the optional libyaml C extension is
# skipped rather than failing. setuptools backend. Build-only module.
fun pkgs =>
  let python_pyyaml_src = {
    nvchecker = {
      source = "pypi",
      pypi = "pyyaml",
    },
    version | default = "6.0.5",
    name = "python-pyyaml-src-%{version}",
    tag = "Source",
    object_hash | default = "0a4ff1cc504d5eb9d6b29df2b701379809d9a98a6d30c09a0ae135feb9b3b5f4",
    origin = {
      tag = "Http",
      url = "https://files.pythonhosted.org/packages/source/P/PyYAML/pyyaml-%{version}.tar.gz",
    },
  }
  in

  let python_pyyaml = {
    name = "python-pyyaml-%{inputs.source.version}",
    tag = "PythonModule",
    deps = {
      build = [
        pkgs.python_setuptools,
      ],
      runtime = [],
      runtime_justified = [
        { package = pkgs.python, reason = "PyYAML is loaded by the Python interpreter" },
      ],
    },
    config = {
      env = {
        PYYAML_FORCE_LIBYAML = "0",
      },
    },
    inputs = {
      source = pkgs.python_pyyaml_src,
    },
  }
  in

  { include [python_pyyaml_src, python_pyyaml] }
