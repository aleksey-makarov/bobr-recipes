let bobrpkgs = import "bobrpkgs.ncl" in
let Module = import "config/lib/module.ncl" in
let meta = import "config/lib/meta.ncl" in
let bobr = import "config/bobr.ncl" in
let remotes = (import "config/remotes/hetzner.ncl") & (import "config/remotes/potato.ncl") in

let Extensions = {
  overlays | Array Dyn | default = [],
  modules | Array Module | default = [],
}
in

fun extensions =>
  let extensions = extensions | Extensions in
  let pkgs = bobrpkgs extensions.overlays in
  fun values =>
    let modules = std.array.fold_left (fun merged module => merged & module) {} extensions.modules in
    let { config, .. } = (meta & bobr.module & remotes & modules & { config = values }) | Module in
    {
      include config,
      package_set | not_exported = pkgs,
      outputs = bobr.outputs config pkgs,
    }
