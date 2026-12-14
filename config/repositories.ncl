let Module = import "lib/module.ncl" in
let Remote = import "remotes/remote.ncl" in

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

let remote_master_url = fun remote =>
  let port = if remote.port == 443 then "" else ":%{std.to_string remote.port}" in
  let ipv6 = std.string.is_match ":" remote.host in
  remote.data_addressing
  |> match {
    'VirtualHosted =>
      if ipv6 then
        std.fail_with "Remote '%{remote.name}' needs a DNS host for virtual-hosted addressing"
      else
        "https://%{remote.bucket}.%{remote.host}%{port}/master",
    'PathStyle =>
      let host =
        if ipv6 && !std.string.is_match "^\\[" remote.host then "[%{remote.host}]" else remote.host
      in
      "https://%{host}%{port}/%{remote.bucket}/master",
  }
in

let resolve_remote = fun remote =>
  if std.array.length remote.trusted_keys_pem == 0 then
    std.fail_with "remote provider '%{remote.name}' requires at least one trusted key"
  else
    {
      kind = "remote",
      master_url = remote_master_url remote,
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
      let name = remote.name in
      if std.string.trim name == "" then
        std.fail_with "secondary provider name must not be empty"
      else if !std.record.has_field name remotes then
        std.fail_with "Unknown secondary provider '%{name}'"
      else
        let backend = resolve_remote (std.record.get name remotes) in
        provider_entries name remote (fun _ => backend),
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

{
  module =
    {
      Schema.bobr.repositories
        | Array Provider
        | doc "Local and remote repositories to use, in lookup order."
        | default
        = ['Remote {}],
      config = {},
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
