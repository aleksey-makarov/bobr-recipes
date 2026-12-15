let recipe = import "../recipe-lib.ncl" in
let bobrpkgs = import "../bobrpkgs.ncl" in
let Module = import "lib/module.ncl" in
let Remote = import "remotes/remote.ncl" in
let { Provider, .. } = import "repositories-lib.ncl" in

let Overlay = Dyn -> Dyn -> Dyn in
let Contribution = {
  order | Number | default = 100,
  overlays | Array Overlay,
}
in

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

let absolute = fun store path =>
  if std.string.is_match "^/" path then path else "%{store}/%{path}"
in

let lookup_remote = fun remotes name =>
  if std.string.trim name == "" then
    std.fail_with "secondary provider name must not be empty"
  else if !std.record.has_field name remotes then
    std.fail_with "Unknown secondary provider '%{name}'"
  else
    std.record.get name remotes
in

let resolve_remote = fun remote =>
  if std.array.length remote.trusted_keys_pem == 0 then
    std.fail_with "remote provider '%{remote.name}' requires at least one trusted key"
  else
    {
      kind = "remote",
      master_url = remote.master_url,
      trusted_keys_pem = remote.trusted_keys_pem,
    }
    & (
      if std.record.has_field "ca_bundle_pem" remote then
        { ca_bundle_pem = remote.ca_bundle_pem }
      else
        {}
    )
in

let provider_entries = fun name { mappings, content, .. } backend_for =>
  if !mappings && !content then
    std.fail_with "secondary provider '%{name}' must enable mappings, content, or both"
  else
    let capabilities =
      (if mappings then ["mappings"] else [])
      @ (if content then ["content"] else [])
    in
    capabilities
    |> std.array.map (fun capability =>
      { include [name, capability], backend = backend_for capability }
    )
in

let resolve_provider = fun store_path remotes =>
  match {
    'Local local =>
      if local.store == "" then
        std.fail_with "Local secondary provider needs a store path"
      else
        let store = absolute store_path local.store in
        let backend = { kind = "local", include store } in
        provider_entries
          "local:%{store}"
          local
          (fun capability =>
            backend & (if capability == "content" then { transfer = local.transfer } else {})
          ),
    'Remote remote =>
      let registered = lookup_remote remotes remote.name in
      let backend = resolve_remote registered in
      std.seq registered (provider_entries remote.name remote (fun _ => backend)),
  }
in

let unique_usage = fun providers =>
  std.array.fold_left
    (fun seen { name, capability, .. } =>
      let key = "%{capability}:%{name}" in
      if std.record.has_field key seen then
        std.fail_with "Secondary provider '%{name}' is selected more than once for %{capability}"
      else
        std.record.insert key true seen
    )
    {}
    providers
in

let request_providers = fun store remotes selected =>
  let providers = std.array.flatten (std.array.map (resolve_provider store remotes) selected) in
  std.seq (unique_usage providers) providers
in

let quote = fun value =>
  "'" ++ std.string.replace "'" "'\\''" value ++ "'"
in

let mk_repo_script = fun remote =>
  let remote | Remote = remote in
  let { endpoint, data_base_url, master_url, .. } = remote in
  let trusted_keys =
    remote.trusted_keys_pem
    |> std.array.map (fun pem => "--trusted-key <(printf '%s' %{quote pem})")
    |> std.string.join " "
  in
  let has_ca_bundle = std.record.has_field "ca_bundle_pem" remote in
  let ca_bundle =
    if has_ca_bundle then "\nca_bundle=%{quote remote.ca_bundle_pem}" else ""
  in
  let ca_arg =
    if has_ca_bundle then " --ca-bundle <(printf '%s' \"$ca_bundle\")" else ""
  in
  if trusted_keys == "" then
    std.fail_with "Remote '%{remote.name}' requires at least one trusted key"
  else
    m%"
      #!/usr/bin/env bash
      # Generated by bobr-config.
      set -euo pipefail

      secrets_dir="$HOME/.config/bobr"
      default_profile=%{quote "bobr-%{remote.name}"}
      export AWS_PROFILE="${AWS_PROFILE:-$default_profile}"
      export AWS_SHARED_CREDENTIALS_FILE="${AWS_SHARED_CREDENTIALS_FILE:-$secrets_dir/aws-credentials}"
      export AWS_ENDPOINT_URL_S3=%{quote endpoint}
      export AWS_REGION=%{quote remote.region}

      repository=%{quote "s3://%{remote.bucket}"}
      master_url=%{quote master_url}
      candidate="$PWD/"%{quote "candidate-master.%{remote.name}.cbor"}%{ca_bundle}

      case "${1:-}" in
        init)
          exec bobr-repo init --repository "$repository"%{ca_arg} "${@:2}"
          ;;
        prepare)
          args=(--master-url "$master_url" --data-base-url %{quote data_base_url}
                --store "$PWD" --output "$candidate")
          ;;
        publish)
          args=(--candidate "$candidate" --signing-key "$secrets_dir/bobr-repository-signing.key.pem")
          ;;
        status|gc)
          args=(--master-url "$master_url")
          ;;
        *)
          exec bobr-repo "$@"
          ;;
      esac

      exec bobr-repo "$1" --repository "$repository" "${args[@]}"%{ca_arg} %{trusted_keys} "${@:2}"
    "%
    ++ "\n"
in

let script_outputs = fun store remotes =>
  std.array.fold_left
    (fun outputs =>
      match {
        'Local _ => outputs,
        'Remote { name, mk_script, .. } =>
          let filename = "repo-%{name}.sh" in
          if !mk_script || std.record.has_field filename outputs then
            outputs
          else
            let remote = lookup_remote remotes name in
            let output =
              std.seq
                remote
                (
                  if std.string.is_match "/" name then
                    std.fail_with "Remote provider '%{name}' cannot contain '/' in its script name"
                  else
                    {
                      path = "%{store}/%{filename}",
                      format = 'Text,
                      executable = true,
                      content = mk_repo_script remote,
                    }
                )
            in
            std.record.insert filename output outputs,
      }
    )
    {}
in

let build_request = fun store_path { build, bobr, .. } =>
  let contributions = build.overlay_contributions in
  let overlays =
    std.record.remove "user" contributions
    |> std.record.to_array
    |> std.array.sort (fun a b =>
      if a.value.order == b.value.order then
        std.string.compare a.field b.field
      else
        std.number.compare a.value.order b.value.order
    )
    |> std.array.map (fun entry => entry.value.overlays)
    |> std.array.flatten
  in
  let pkgs = bobrpkgs (overlays @ contributions.user.overlays) in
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
    overlay_contributions | { _ : Contribution } | not_exported | default = {},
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
