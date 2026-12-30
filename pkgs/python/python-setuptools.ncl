# setuptools -- the classic PEP 517 build backend. Self-hosting: it builds its
# own wheel from source (pyproject backend-path), so it needs no other backend.
# Build-only module.
fun pkgs =>
  let python_setuptools_src = {
    nvchecker = {
      source = "pypi",
      pypi = "setuptools",
    },
    version | default = "84.2.1",
    name = "python-setuptools-src-%{version}",
    tag = "Source",
    object_hash | default = "3ff8b3b5492a0aa66960f4419365a86b84e013070d4313e4d4a6894f5d64d6bc",
    origin = {
      tag = "Http",
      url = "https://files.pythonhosted.org/packages/source/s/setuptools/setuptools-%{version}.tar.gz",
    },
  }
  in

  let python_setuptools = {
    name = "python-setuptools-%{inputs.source.version}",
    tag = "PythonModule",
    deps = {
      build = [],
      runtime = [],
      runtime_justified = [
        { package = pkgs.python, reason = "setuptools is loaded by the Python interpreter" },
      ],
    },
    config = {},
    inputs = {
      source = pkgs.python_setuptools_src,
    },
  }
  in

  { include [python_setuptools_src, python_setuptools] }
