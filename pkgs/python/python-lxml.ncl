fun pkgs =>
  let python_lxml_src = {
    nvchecker = {
      source = "pypi",
      pypi = "lxml",
    },
    version | default = "6.2.1",
    name = "python-lxml-src-%{version}",
    tag = "Source",
    object_hash | default = "6cb01e7459e7a99d0e446ef323ec4e2c50549407d606756d1ed5f3e0dc82b8c6",
    origin = {
      tag = "Http",
      url = "https://files.pythonhosted.org/packages/source/l/lxml/lxml-%{version}.tar.gz",
    },
  }
  in

  let python_lxml = {
    name = "python-lxml-%{inputs.source.version}",
    tag = "PythonModule",
    deps = {
      build = [
        pkgs.python_setuptools,
        pkgs.libxml2,
        pkgs.libxslt,
      ],
      runtime = [
        pkgs.libxml2,
        pkgs.libxslt,
      ],
      runtime_justified = [
        { package = pkgs.python, reason = "lxml.etree is loaded by the Python interpreter" },
      ],
    },
    config = {},
    inputs = {
      source = pkgs.python_lxml_src,
    },
  }
  in

  { include [python_lxml_src, python_lxml] }
