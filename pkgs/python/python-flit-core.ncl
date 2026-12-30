# flit_core -- the PEP 517 build backend at the base of the Python packaging
# stack. It bootstraps from its own source (pyproject backend-path = ["."]), so
# it needs no other backend. Build-only module.
fun pkgs =>
  let python_flit_core_src = {
    nvchecker = {
      source = "pypi",
      pypi = "flit-core",
    },
    version | default = "4.2.0",
    name = "python-flit-core-src-%{version}",
    tag = "Source",
    object_hash | default = "84e4e4d8fdd45ba2613800a3ebc6834de26d47ec9746efc3719f94181137b460",
    origin = {
      tag = "Http",
      url = "https://files.pythonhosted.org/packages/source/f/flit-core/flit_core-%{version}.tar.gz",
    },
  }
  in

  let python_flit_core = {
    name = "python-flit-core-%{inputs.source.version}",
    tag = "PythonModule",
    deps = {
      build = [],
      runtime = [],
      runtime_justified = [
        { package = pkgs.python, reason = "flit_core is loaded by the Python interpreter" },
      ],
    },
    config = {},
    inputs = {
      source = pkgs.python_flit_core_src,
    },
  }
  in

  { include [python_flit_core_src, python_flit_core] }
