let request = import "../request.ncl" in
let Module = import "lib/module.ncl" in
let repositories = import "repositories.ncl" in
let shell_script = import "shell-script.ncl" in
let contracts = import "../request/contracts.ncl" in

{
  module =
    (
      {
        Schema.bobr.build = {
          goals | Array String | doc "Package-set attributes to build, in order." | default = ["gzip_src"],
          jobs | contracts.Jobs | doc "Maximum concurrent builders. Zero uses Bobr's default." | default = 0,
          quiet | Bool | doc "Suppress the live build progress display." | default = false,
          limits | contracts.Limits | default = {},
          progress | contracts.ProgressPolicy | default = { mode = "auto" },
        },
        Schema.bobr.qemu.image
          | String
          | std.contract.from_predicate (fun image => image == "plain" || image == "gnome")
          | doc "Image to boot with run-qemu.sh (plain or gnome)."
          | default
          = "plain",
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
            limits = bobr.build.limits,
            progress = bobr.build.progress,
            secondaries.providers = repositories.read_providers store_path bobr.repositories,
          },
      },
      repositories.output store_path bobr.publish bobr.repositories "repo_prepare.sh" "prepare_repository",
      repositories.output store_path bobr.publish bobr.repositories "repo_publish.sh" "publish_repository",
      {
        path = "%{store_path}/run-qemu.sh",
        format = "text",
        executable = true,
        content =
          shell_script {
            library = "%{store_path}/bobr-recipes/config/run-qemu.sh",
            command = "run_qemu",
            variables = { qemu_store = store_path, qemu_image = bobr.qemu.image },
          },
      },
    ],
}
