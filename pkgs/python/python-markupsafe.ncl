# MarkupSafe -- string escaping used by Jinja2 and Mako. Ships an optional C
# speedup that builds against the interpreter headers (present via the python
# build dep). setuptools backend. Build-only module.
fun pkgs =>
  let python_markupsafe_src = {
    nvchecker = {
      source = "pypi",
      pypi = "markupsafe",
    },
    version | default = "3.0.4",
    name = "python-markupsafe-src-%{version}",
    tag = "Source",
    object_hash | default = "2e9ad7dd851bf45fab9f75cbff4cb493fee9979e8d8c7c9c3ee119022518edd6",
    origin = {
      tag = "Http",
      url = "https://files.pythonhosted.org/packages/source/M/MarkupSafe/markupsafe-%{version}.tar.gz",
    },
  }
  in

  let python_markupsafe = {
    name = "python-markupsafe-%{inputs.source.version}",
    tag = "PythonModule",
    deps = {
      build = [
        pkgs.python_setuptools,
      ],
      runtime = [],
      runtime_justified = [
        { package = pkgs.python, reason = "MarkupSafe is loaded by the Python interpreter" },
      ],
    },
    config = {},
    inputs = {
      source = pkgs.python_markupsafe_src,
    },
  }
  in

  { include [python_markupsafe_src, python_markupsafe] }
