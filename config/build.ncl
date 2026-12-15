let recipe = import "../recipe-lib.ncl" in
let Module = import "lib/module.ncl" in
let { Provider, request_providers, script_outputs, .. } = import "repositories-lib.ncl" in

let FixedActivityRows =
  std.contract.custom (fun label value =>
    let rows = if value == null then 5 else value in
    std.contract.check
      (std.contract.all_of [std.number.Nat, std.contract.from_predicate (fun rows => rows > 0)])
      label
      rows
  )
in

let HostLimit = {
  host | String | doc "Host this limit applies to." | default = "example.org",
  limit
    | std.number.Nat
    | std.contract.from_predicate (fun limit => limit > 0)
    | doc "Maximum concurrent downloads from this host."
    | default
    = 1,
}
in
let BuildLimits = {
  per_host_default | Number | doc "Maximum concurrent downloads per host. Zero uses Bobr's default." | default = 0,
  max_connections | Number | doc "Maximum concurrent downloads. Zero uses Bobr's default." | default = 0,
  max_local_jobs | Number | doc "Maximum concurrent local acquisition jobs. Zero uses Bobr's default." | default = 0,
  per_host | Array HostLimit | doc "Download limits for specific hosts." | default = [],
}
in
let request_limits = fun { per_host = overrides, ..global } =>
  std.record.filter (fun _ limit => limit > 0) global
  & (
    if std.array.length overrides == 0 then
      {}
    else
      {
        per_host =
          overrides
          |> std.array.map (fun { host, limit } => { field = host, value = limit })
          |> std.record.from_array,
      }
  )
in

let build_request = fun store_path { build, bobr, .. } =>
  let pkgs = build.package_set in
  let goals =
    build.goals
    |> std.array.map (fun attribute =>
      if std.record.has_field attribute pkgs then
        std.record.get attribute pkgs
      else
        std.fail_with "Unknown build goal '%{attribute}'"
    )
  in
  recipe.to_request_goals { recipes_path = "%{store_path}/bobr-recipes" } pkgs goals
  & {
    schema = "bobr-request-v8",
    store = store_path,
    progress =
      build.progress
      |> match {
        'Auto => { mode = "auto" },
        'Summary => { mode = "summary" },
        'Fixed rows => { mode = "fixed", max_lines = rows + 3 },
      },
    limits = request_limits build.limits,
    secondaries = {
      repository_cache = "%{store_path}/repository-cache",
      providers = request_providers store_path bobr.remotes build.providers,
    },
  }
  & (if build.jobs == 0 then {} else { jobs = build.jobs })
  & (if build.quiet then { quiet = true } else {})
in

{
  Schema.build = {
    package_set | Dyn | not_exported,
    goals
      | Array String
      | doc "Package-set attributes to build, in order."
      | default
      = ["qemu_gnome_image", "initrd", "linux_bzimage"],
    jobs | std.number.Nat | doc "Maximum concurrent builders. Zero uses Bobr's default." | default = 0,
    quiet | Bool | doc "Suppress the live build progress display." | default = false,
    limits | BuildLimits | default = {},
    providers
      | Array Provider
      | doc "Local and remote repositories to use, in lookup order."
      | default
      = ['Remote {}],
    progress
      | [| 'Auto, 'Summary, 'Fixed FixedActivityRows |]
      | doc "Live progress display. Auto chooses the size, Summary shows status only, and Fixed sets the number of activity rows."
      | default
      = 'Auto,
  },

  config.meta.outputs =
    let store = config.meta.work_dir in
    {
      request = {
        path = "%{store}/request.json",
        format = 'Json,
        content = build_request store config,
      },
    }
    & script_outputs store config.bobr.remotes config.build.providers,
} | Module
