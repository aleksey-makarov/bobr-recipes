let Module = import "lib/module.ncl" in
let shell_script = import "shell-script.ncl" in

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

let default_provider = fun preset =>
  {
    mappings | priority -50 = true,
    content | priority -50 = true,
    remote = {
      master_url | priority -50 = preset.data_url ++ "master",
      trusted_keys | priority -50 = ["bobr-recipes/signing-key-1.pub.pem"],
      ca_bundle | priority -50 = preset.ca_bundle,
    },
  }
in

let resolve_provider = fun store overrides =>
  let resolve = absolute store in
  let providers = std.record.map (fun _ preset => default_provider preset) presets & overrides in
  fun name =>
    if !std.record.has_field name providers then
      std.fail_with "Unknown secondary provider '%{name}'"
    else
      let provider = std.record.get name providers & { include name } in
      if std.record.has_field "local" provider then
        provider & { local.store | force = resolve provider.local.store }
      else if std.record.has_field "remote" provider then
        let original_remote = provider.remote in
        provider
        & {
          remote.trusted_keys | force = std.array.map resolve original_remote.trusted_keys,
          remote.ca_bundle | force =
            resolve (
              if std.record.has_field "ca_bundle" original_remote then original_remote.ca_bundle else ""
            ),
        }
      else
        provider
in

{
  module =
    {
      Schema.bobr.repositories = {
        read | Array String | doc "Repositories and local stores to read, in lookup order." | default = [],
        providers | { _ : Dyn } | doc "Additional named providers and overrides for public or potato." | default = {},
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
      config = {},
    } | Module,

  read_providers = fun store settings =>
    std.array.map (resolve_provider store settings.providers) settings.read,

  output = fun store publish settings filename command =>
    let name = publish.repository in
    let published_provider = resolve_provider store settings.providers name in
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
                  repo_trusted_keys = published_provider.remote.trusted_keys,
                  repo_ca_bundle = published_provider.remote.ca_bundle,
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
