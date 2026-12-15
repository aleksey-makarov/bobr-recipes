let Module = import "config/lib/module.ncl" in

let Extensions = {
  overlays | Array Dyn | default = [],
  modules | Array Module | default = [],
}
in

fun extensions =>
  let extensions = extensions | Extensions in
  let modules =
    [
      import "config/lib/meta.ncl",
      import "config/build.ncl",
      { config.build.overlay_contributions.user.overlays = extensions.overlays },
      import "config/qemu.ncl",
      import "config/potato.ncl",
      import "config/public.ncl",
    ]
    @ extensions.modules
  in
  let merged = std.array.fold_left (fun acc module => acc & module) {} modules in
  fun values =>
    let result | Module = merged & { config = values } in
    result.config
