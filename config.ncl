let bobrpkgs = import "bobrpkgs.ncl" in
let Module = import "config/lib/module.ncl" in

let Extensions = {
  overlays | Array Dyn | default = [],
  modules | Array Module | default = [],
}
in

fun extensions =>
  let extensions = extensions | Extensions in
  let pkgs = bobrpkgs extensions.overlays in
  let builtins = [
    import "config/lib/meta.ncl",
    (import "config/bobr.ncl") pkgs,
    (import "config/repositories.ncl").module,
    import "config/potato.ncl",
    import "config/public.ncl",
  ]
  in
  let modules = std.array.fold_left (fun merged module => merged & module) {} (builtins @ extensions.modules) in
  fun values =>
    let result | Module =
      modules
      & {
        Schema.package_set | Dyn | not_exported,
        config = values & { package_set = pkgs },
      }
    in
    result.config
