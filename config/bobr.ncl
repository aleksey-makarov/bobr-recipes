let recipe = import "../recipe-lib.ncl" in
let Module = import "lib/module.ncl" in
let { Option } = import "lib/option.ncl" in
let repositories = import "repositories.ncl" in
let shell_script = import "shell-script.ncl" in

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

let request = fun store_path pkgs bobr =>
  let build = bobr.build in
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
      build.progress_rows
      |> match {
        'None => { mode = "auto" },
        'Some rows if rows == 0 => { mode = "summary" },
        'Some rows => { mode = "fixed", max_lines = rows + 3 },
      },
    limits = request_limits build.limits,
    secondaries = {
      repository_cache = "%{store_path}/repository-cache",
      providers = repositories.read_providers store_path bobr.repositories,
    },
  }
  & (if build.jobs == 0 then {} else { jobs = build.jobs })
  & (if build.quiet then { quiet = true } else {})
in

{
  module =
    (
      {
        Schema.bobr.build = {
          goals | Array String | doc "Package-set attributes to build, in order." | default = ["world"],
          jobs | std.number.Nat | doc "Maximum concurrent builders. Zero uses Bobr's default." | default = 0,
          quiet | Bool | doc "Suppress the live build progress display." | default = false,
          limits | BuildLimits | default = {},
          # The editor uses Number to infer the initial value for Set.
          progress_rows
            | Option Number
            | Option std.number.Nat
            | doc "Maximum number of activity rows in live progress. Unset chooses automatically. Zero shows only status lines."
            | default
            = 'None,
        },
        Schema.bobr.qemu
          | [| 'plain, 'gnome, 'weston |]
          | doc "QEMU image to boot. plain = base system, gnome = GNOME desktop, weston = minimal Wayland system."
          | default
          = 'plain,
        config = {},
      }
      & repositories.module
    ) | Module,

  outputs = fun config pkgs =>
    let store_path = config.meta.work_dir in
    let bobr = config.bobr in
    [
      {
        path = "%{store_path}/request.json",
        format = "json",
        content = request store_path pkgs bobr,
      },
      {
        path = "%{store_path}/run-qemu.sh",
        format = "text",
        executable = true,
        content =
          shell_script {
            library = "%{store_path}/bobr-recipes/config/run-qemu.sh",
            command = "run_qemu",
            variables = { qemu_store = store_path, qemu_image = std.to_string bobr.qemu },
          },
      },
    ],
}
