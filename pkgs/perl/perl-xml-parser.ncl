# XML::Parser -- Perl wrapper around expat. intltool needs it at build time.
# Build-only Perl module with a native expat dependency.
fun pkgs =>
  let perl_xml_parser_src = {
    nvchecker = {
      source = "regex",
      url = "https://fastapi.metacpan.org/v1/release/XML-Parser",
      regex = "\"archive\"\\s*:\\s*\"XML-Parser-(\\d+(?:\\.\\d+)+)\\.tar\\.gz\"",
    },
    version | default = "2.61",
    name = "perl-xml-parser-src-%{version}",
    tag = "Source",
    object_hash | default = "d9ff14ec95b1437c28e98767a5999d294f5e37f07447b72c0932d30ab1e74311",
    origin = {
      tag = "Http",
      url = "https://cpan.metacpan.org/authors/id/T/TO/TODDR/XML-Parser-%{version}.tar.gz",
    },
  }
  in

  let perl_xml_parser = {
    name = "perl-xml-parser-%{inputs.source.version}",
    tag = "PerlModule",
    deps = {
      build = [
        pkgs.perl_file_sharedir_install,
        pkgs.perl_file_sharedir,
        pkgs.expat,
      ],
      runtime = [
        pkgs.expat,
      ],
      runtime_justified = [
        { package = pkgs.perl_file_sharedir, reason = "XML::Parser::Expat locates encodings with File::ShareDir" },
        { package = pkgs.perl, reason = "XML::Parser is loaded by the Perl interpreter" },
      ],
    },
    config = {},
    inputs = {
      source = pkgs.perl_xml_parser_src,
    },
  }
  in

  { include [perl_xml_parser_src, perl_xml_parser] }
