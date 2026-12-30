fun pkgs =>
  let perl_file_sharedir_install_src = {
    nvchecker = {
      source = "regex",
      url = "https://fastapi.metacpan.org/v1/release/File-ShareDir-Install",
      regex = "\"archive\"\\s*:\\s*\"File-ShareDir-Install-(\\d+(?:\\.\\d+)+)\\.tar\\.gz\"",
    },
    version | default = "0.14",
    name = "perl-file-sharedir-install-src-%{version}",
    tag = "Source",
    object_hash
      | default
      = "8f9533b198f2d4a9a5288cbc7d224f7679ad05a7a8573745599789428bc5aea0",
    origin = {
      tag = "Http",
      url = "https://cpan.metacpan.org/authors/id/E/ET/ETHER/File-ShareDir-Install-%{version}.tar.gz",
    },
  }
  in

  let perl_file_sharedir_install = {
    name = "perl-file-sharedir-install-%{inputs.source.version}",
    tag = "PerlModule",
    deps = {
      build = [],
      runtime = [],
      runtime_justified = [
        { package = pkgs.perl, reason = "File::ShareDir::Install is loaded by the Perl interpreter" },
      ],
    },
    config = {},
    inputs = {
      source = pkgs.perl_file_sharedir_install_src,
    },
  }
  in

  { include [perl_file_sharedir_install_src, perl_file_sharedir_install] }
