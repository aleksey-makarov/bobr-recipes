let Module = import "lib/module.ncl" in
let Remote = import "remotes/remote.ncl" in
let mk_repo_script = import "mk-bobr-repo-script.ncl" in

let absolute = fun store path =>
  if std.string.is_match "^/" path then path else "%{store}/%{path}"
in

let Provider = [|
  'Remote {
    name | String | doc "Name of a registered remote repository." | default = "public",
    mappings | Bool | doc "Use authoritative BuildKey and ReuseKey mappings from this backend." | default = true,
    content | Bool | doc "Use verified object and fs-file content from this backend." | default = true,
  },
  'Local {
    store | String | doc "Read-only bobr store path, resolved relative to the store." | default = "../bobr-store",
    transfer
      | String
      | std.contract.from_predicate (fun policy => policy == "hardlink" || policy == "copy")
      | doc "Use `hardlink` on matching filesystems or `copy` for independent inodes."
      | default
      = "hardlink",
    mappings | Bool | doc "Use authoritative BuildKey and ReuseKey mappings from this backend." | default = true,
    content | Bool | doc "Use verified object and fs-file content from this backend." | default = true,
  }
|]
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

let script_outputs = fun store remotes =>
  std.array.fold_left
    (fun outputs =>
      match {
        'Local _ => outputs,
        'Remote { name, .. } =>
          let filename = "repo-%{name}.sh" in
          if std.record.has_field filename outputs then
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

{
  module =
    {
      Schema.bobr.providers
        | Array Provider
        | doc "Local and remote repositories to use, in lookup order."
        | default
        = ['Remote {}],
      config.meta.outputs = script_outputs config.meta.work_dir config.bobr.remotes config.bobr.providers,
    } | Module,

  register_remote = fun remote =>
    let remote | Remote = remote in
    {
      Schema.bobr.remotes | { _ : Remote } | not_exported | default = {},
      config.bobr.remotes."%{remote.name}" = remote,
    } | Module,

  read_providers = fun store remotes selected =>
    let providers = std.array.flatten (std.array.map (resolve_provider store remotes) selected) in
    std.seq (unique_usage providers) providers,
}
