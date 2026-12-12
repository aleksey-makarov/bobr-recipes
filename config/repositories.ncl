let Module = import "lib/module.ncl" in

let absolute = fun store path =>
  if std.string.is_match "^/" path then path else "%{store}/%{path}"
in

let LocalProvider = {
  name | String | doc "Name used to select this local store." | default = "previous",
  store | String | doc "Read-only bobr store path, resolved relative to the store." | default = "../bobr-store",
  transfer
    | String
    | std.contract.from_predicate (fun policy => policy == "hardlink" || policy == "copy")
    | doc "Use `hardlink` on matching filesystems or `copy` for independent inodes."
    | default
    = "hardlink",
}
in
let ProviderUse = {
  name | String | doc "Name of a local store or a registered remote." | default = "public",
  mappings | Bool | doc "Use authoritative BuildKey and ReuseKey mappings from this backend." | priority -50 = true,
  content | Bool | doc "Use verified object and fs-file content from this backend." | priority -50 = true,
}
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

let backends = fun settings =>
  let remotes =
    std.record.get_or "remotes" {} settings
    |> std.record.to_array
    |> std.array.map (fun { field, value = backend } => { include field, value = 'Remote backend })
  in
  let local =
    settings.local
    |> std.array.map (fun provider => { field = provider.name, value = 'Local provider })
  in
  std.record.from_array (remotes @ local)
in

let resolve_provider = fun store_path providers { name, mappings, content } =>
  if !std.record.has_field name providers then
    std.fail_with "Unknown secondary provider '%{name}'"
  else if name == "" then
    std.fail_with "secondary provider name must not be empty"
  else if !mappings && !content then
    std.fail_with "secondary provider '%{name}' must enable mappings, content, or both"
  else
    let backend_for =
      std.record.get name providers
      |> match {
        'Remote remote =>
          let backend = resolve_remote remote in
          fun _ => backend,
        'Local local =>
          if local.store == "" then
            std.fail_with "Local secondary provider '%{name}' needs a store path"
          else
            let backend = { kind = "local", store = absolute store_path local.store } in
            fun capability =>
              backend & (if capability == "content" then { transfer = local.transfer } else {}),
      }
    in
    let capabilities =
      (if mappings then ["mappings"] else [])
      @ (if content then ["content"] else [])
    in
    capabilities
    |> std.array.map (fun capability =>
      { include [name, capability], backend = backend_for capability }
    )
in

let unique_usage = fun capability selected =>
  std.array.fold_left
    (fun seen entry =>
      if !std.record.get capability entry then
        seen
      else if std.record.has_field entry.name seen then
        std.fail_with "Secondary provider '%{entry.name}' is selected more than once for %{capability}"
      else
        std.record.insert entry.name true seen
    )
    {}
    selected
in

{
  module =
    {
      Schema.bobr.repositories = {
        local | Array LocalProvider | doc "Local stores available for reuse." | default = [],
        use | Array ProviderUse | doc "Providers and capabilities to use, in lookup order." | default = [{}],
      },
      config = {},
    } | Module,

  read_providers = fun store settings =>
    let selected = settings.use in
    let providers = backends settings in
    std.seq
      (unique_usage "mappings" selected)
      (
        std.seq
          (unique_usage "content" selected)
          (std.array.flatten (std.array.map (resolve_provider store providers) selected))
      ),
}
