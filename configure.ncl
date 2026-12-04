let bobrpkgs = import "bobrpkgs.ncl" in
let request = import "request.ncl" in
let Module = import "config-lib/module.ncl" in
let meta = import "config-lib/meta.ncl" in

let build = {
  Schema.build.goals
    | Array String
    | doc "Package-set attributes to build, in order."
    | default
    = ["gzip_src"],
}
in

fun _extensions values =>
  let { config, .. } = (meta & build & { config = values }) | Module in
  let store_path = config.meta.work_dir in
  let pkgs = bobrpkgs [] in
  {
    include config,
    outputs = [
      {
        path = "%{store_path}/request.json",
        format = "json",
        content =
          request {
            include [store_path, pkgs],
            recipes_path = "%{store_path}/bobr-recipes",
            goals =
              std.array.map
                (fun attribute =>
                  if std.record.has_field attribute pkgs then
                    std.record.get attribute pkgs
                  else
                    std.fail_with "Unknown build goal '%{attribute}'"
                )
                config.build.goals,
          },
      },
    ],
  }
