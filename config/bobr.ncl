let request = import "../request.ncl" in
let Module = import "lib/module.ncl" in
let { Option } = import "lib/option.ncl" in
let repositories = import "repositories.ncl" in
let shell_script = import "shell-script.ncl" in
let contracts = import "../request/contracts.ncl" in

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
let BuildLimits =
  contracts.GlobalLimits
  & {
    per_host | Array HostLimit | doc "Download limits for specific hosts." | default = [],
  }
in
let request_limits = fun { per_host = overrides, ..global } =>
  global
  & {
    per_host =
      overrides
      |> std.array.map (fun { host, limit } => { field = host, value = limit })
      |> std.record.from_array,
  }
in

{
  module =
    (
      {
        Schema.bobr.build = {
          goals | Array String | doc "Package-set attributes to build, in order." | default = ["gzip_src"],
          jobs | contracts.Jobs | doc "Maximum concurrent builders. Zero uses Bobr's default." | default = 0,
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
                bobr.build.goals,
            jobs = bobr.build.jobs,
            quiet = bobr.build.quiet,
            limits = request_limits bobr.build.limits,
            progress =
              bobr.build.progress_rows
              |> match {
                'None => 'Auto,
                'Some rows => if rows == 0 then 'Summary else 'Fixed (rows + 3),
              },
            secondaries.providers = repositories.read_providers store_path bobr.repositories,
          },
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
