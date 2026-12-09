let Module = import "lib/module.ncl" in
let shell_script = import "shell-script.ncl" in
let contracts = import "../request/contracts.ncl" in

let PositiveInteger =
  std.contract.all_of [
    Number,
    std.contract.from_predicate (fun value => std.number.is_integer value && value > 0),
  ]
in
let RetentionDuration =
  std.contract.all_of [
    String,
    std.contract.from_predicate (fun value => std.string.is_match "^[0-9]+([smhd])?$" value),
  ]
in
let RotationPolicy = {
  max_active_content_bytes
    | PositiveInteger
    | doc "Start another slot after the active slot reaches this encoded content size."
    | default
    = 200000000000,
  max_current_slots
    | PositiveInteger
    | doc "Rotate instead of adding a slot after this many current slots exist."
    | default
    = 3,
  retention
    | RetentionDuration
    | doc "Grace period for replaced or rotated slot state: integer seconds or an s/m/h/d suffix."
    | default
    = "1d",
}
in
let presets = {
  public = {
    endpoint = "https://nbg1.your-objectstorage.com",
    data_url = "https://bobr.nbg1.your-objectstorage.com/",
    region = "nbg1",
    ca_bundle = "",
  },
  potato = {
    endpoint = "https://192.168.0.169:7070",
    data_url = "https://192.168.0.169:7070/bobr/",
    region = "us-east-1",
    ca_bundle = ".config/bobr/local-repository-ca.cert.pem",
  },
}
in

let absolute = fun store path =>
  if path == "" || std.string.is_match "^/" path then path else "%{store}/%{path}"
in

let default_trusted_keys = ["bobr-recipes/signing-key-1.pub.pem"] in
let LocalProvider =
  contracts.ProviderCapabilities
  & contracts.LocalProviderBackend
  & {
    name | String | doc "Name used in the read list." | default = "previous",
    store | default = "../bobr-store",
    transfer | default = "copy",
  }
in
let RemoteBackend =
  contracts.RemoteProviderBackend
  & {
    master_url | default = "https://example.org/bobr/master",
    trusted_keys | default = default_trusted_keys,
  }
in
let RemoteProvider =
  contracts.ProviderCapabilities
  & RemoteBackend
  & {
    name | String | doc "Name used in the read list." | default = "team",
  }
in
let PresetProvider = contracts.ProviderCapabilities & { remote | RemoteBackend } in

let default_provider = fun preset =>
  {
    mappings | priority -50 = true,
    content | priority -50 = true,
    remote = {
      master_url | priority -50 = preset.data_url ++ "master",
      trusted_keys | priority -50 = default_trusted_keys,
      ca_bundle | priority -50 = preset.ca_bundle,
    },
  }
in

let resolve_remote = fun store remote =>
  {
    master_url = remote.master_url,
    trusted_keys = std.array.map (absolute store) remote.trusted_keys,
    ca_bundle = absolute store remote.ca_bundle,
  }
in

let resolve_provider = fun store_path settings =>
  let built_in =
    std.record.fields presets
    |> std.array.map (fun name =>
      let { mappings, content, remote = backend } = std.record.get name settings in
      { include [name, mappings, content], remote = resolve_remote store_path backend }
    )
  in
  let local =
    settings.local
    |> std.array.map (fun provider =>
      let { name, mappings, content, transfer, .. } = provider in
      {
        include [name, mappings, content],
        local =
          { store = absolute store_path provider.store }
          & (if content then { include transfer } else {}),
      }
    )
  in
  let remote =
    settings.remote
    |> std.array.map (fun provider =>
      let { name, mappings, content, .. } = provider in
      { include [name, mappings, content], remote = resolve_remote store_path provider }
    )
  in
  let providers =
    (built_in @ local @ remote)
    |> std.array.map (fun provider => { field = provider.name, value = provider })
    |> std.record.from_array
  in
  fun name =>
    if !std.record.has_field name providers then
      std.fail_with "Unknown secondary provider '%{name}'"
    else
      std.record.get name providers
in

{
  module =
    {
      Schema.bobr.repositories = {
        read | Array String | doc "Repositories and local stores to read, in lookup order." | default = [],
        providers = {
          public | PresetProvider,
          potato | PresetProvider,
          local | Array LocalProvider | doc "Additional local store providers." | default = [],
          remote | Array RemoteProvider | doc "Additional remote repository providers." | default = [],
        },
      },
      Schema.bobr.publish = {
        repository
          | String
          | std.contract.from_predicate (fun name => name == "" || std.record.has_field name presets)
          | doc "Destination for publication (public or potato). An empty name disables publication."
          | default
          = "",
        credentials_file | String | doc "Optional AWS credentials file." | default = "",
        signing_key | String | doc "Private key file used by repo_publish.sh." | default = "",
        create_bucket_if_missing | Bool | doc "Allow repo_prepare.sh to initialize a missing bucket." | default = false,
        rotation | RotationPolicy | default = {},
      },
      config.bobr.repositories.providers = std.record.map (fun _ preset => default_provider preset) presets,
    } | Module,

  read_providers = fun store settings =>
    std.array.map (resolve_provider store settings.providers) settings.read,

  output = fun store publish settings filename command =>
    let name = publish.repository in
    let remote = resolve_remote store (std.record.get name settings.providers).remote in
    let preset = std.record.get name presets in
    let resolve = absolute store in
    {
      path = "%{store}/%{filename}",
      format = "text",
      executable = true,
      content =
        shell_script {
          library = "%{store}/bobr-recipes/config/repository.sh",
          include command,
          variables =
            { repo_name = name }
            & (
              if name == "" then
                {}
              else
                {
                  repo_store = store,
                  repo_bucket = "s3://bobr",
                  repo_endpoint = preset.endpoint,
                  repo_region = preset.region,
                  repo_data_url = preset.data_url,
                  repo_master_url = preset.data_url ++ "master",
                  repo_trusted_keys = remote.trusted_keys,
                  repo_ca_bundle = remote.ca_bundle,
                  repo_aws_profile = "bobr-%{name}",
                  repo_credentials_file = resolve publish.credentials_file,
                  repo_signing_key = resolve publish.signing_key,
                  repo_create_bucket = if publish.create_bucket_if_missing then "1" else "0",
                  repo_max_active_content_bytes = std.to_string publish.rotation.max_active_content_bytes,
                  repo_max_current_slots = std.to_string publish.rotation.max_current_slots,
                  repo_retention = publish.rotation.retention,
                }
            ),
        },
    },
}
