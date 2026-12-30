# packaging -- version/specifier/marker utilities used across the packaging
# ecosystem (meson imports it). flit_core backend. Build-only module.
fun pkgs =>
  let python_packaging_src = {
    nvchecker = {
      source = "pypi",
      pypi = "packaging",
    },
    version | default = "26.4",
    name = "python-packaging-src-%{version}",
    tag = "Source",
    object_hash | default = "c4b671c41ddb9bf26e543c37723610d28fb6bf7affc4da17cf048d419d2c062a",
    origin = {
      tag = "Http",
      url = "https://files.pythonhosted.org/packages/source/p/packaging/packaging-%{version}.tar.gz",
    },
  }
  in

  let python_packaging = {
    name = "python-packaging-%{inputs.source.version}",
    tag = "PythonModule",
    deps = {
      build = [
        pkgs.python_flit_core,
      ],
      runtime = [],
      runtime_justified = [
        { package = pkgs.python, reason = "packaging is loaded by the Python interpreter" },
      ],
    },
    config = {},
    inputs = {
      source = pkgs.python_packaging_src,
    },
  }
  in

  { include [python_packaging_src, python_packaging] }
