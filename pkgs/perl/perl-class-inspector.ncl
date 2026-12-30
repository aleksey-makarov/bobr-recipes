fun pkgs =>
  let perl_class_inspector_src = {
    nvchecker = {
      source = "regex",
      url = "https://fastapi.metacpan.org/v1/release/Class-Inspector",
      regex = "\"archive\"\\s*:\\s*\"Class-Inspector-(\\d+(?:\\.\\d+)+)\\.tar\\.gz\"",
    },
    version | default = "1.36",
    name = "perl-class-inspector-src-%{version}",
    tag = "Source",
    object_hash
      | default
      = "cc295d23a472687c24489d58226ead23b9fdc2588e522f0b5f0747741700694e",
    origin = {
      tag = "Http",
      url = "https://cpan.metacpan.org/authors/id/P/PL/PLICEASE/Class-Inspector-%{version}.tar.gz",
    },
  }
  in

  let perl_class_inspector = {
    name = "perl-class-inspector-%{inputs.source.version}",
    tag = "PerlModule",
    deps = {
      build = [],
      runtime = [],
      runtime_justified = [
        { package = pkgs.perl, reason = "Class::Inspector is loaded by the Perl interpreter" },
      ],
    },
    config = {},
    inputs = {
      source = pkgs.perl_class_inspector_src,
    },
  }
  in

  { include [perl_class_inspector_src, perl_class_inspector] }
