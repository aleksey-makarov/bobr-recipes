let FixedProgressLines =
  std.contract.all_of [
    Number,
    std.contract.from_predicate (fun value => std.number.is_integer value && value >= 4),
  ]
in
let TaggedUnion = fun discriminator =>
  fun variants =>
    std.contract.custom (fun label value =>
      if !std.is_record value then
        'Error { message = "expected a record" }
      else if !std.record.has_field discriminator value then
        'Error { message = "missing discriminator field '%{discriminator}'" }
      else
        let tag = std.record.get discriminator value in
        if !std.is_string tag then
          'Error { message = "discriminator field '%{discriminator}' must be a string" }
        else if std.record.has_field tag variants then
          std.contract.check (std.record.get tag variants) label value
        else
          'Error {
            message = "unknown %{discriminator} '%{tag}'; expected one of: %{std.string.join ", " (std.record.fields variants)}",
          }
    )
in
let ProgressPolicyContract =
  TaggedUnion
    "mode"
    {
      auto = { mode | std.contract.Equal "auto" },
      summary = { mode | std.contract.Equal "summary" },
      fixed = {
        mode | std.contract.Equal "fixed",
        max_lines | FixedProgressLines,
      },
    }
in
let LocalTransferPolicyContract =
  std.contract.all_of [
    String,
    std.contract.from_predicate (fun value => value == "hardlink" || value == "copy"),
  ]
in
let LocalProviderBackendContract = {
  store
    | String
    | doc "Read-only bobr store path, resolved relative to the store.",
  transfer
    | LocalTransferPolicyContract
    | doc "Use `hardlink` on matching filesystems or `copy` for independent inodes."
    | optional,
}
in
let RemoteProviderBackendContract = {
  master_url
    | String
    | doc "Absolute HTTPS URL of the signed repository master.",
  trusted_keys
    | Array String
    | doc "Pinned master signing keys, resolved relative to the store.",
  ca_bundle
    | String
    | doc "Optional HTTPS CA bundle, resolved relative to the store."
    | default
    = "",
}
in
let ProviderCapabilities = {
  mappings
    | Bool
    | doc "Use authoritative BuildKey and ReuseKey mappings from this backend."
    | default
    = false,
  content
    | Bool
    | doc "Use verified object and fs-file content from this backend."
    | default
    = false,
}
in
let SecondaryProviderContract =
  ProviderCapabilities
  & {
    name
      | String
      | doc "Unique diagnostic name within each enabled capability.",
    local | LocalProviderBackendContract | optional,
    remote | RemoteProviderBackendContract | optional,
  }
in
let check_secondary_provider = fun entry =>
  let has_local = std.record.has_field "local" entry in
  let has_remote = std.record.has_field "remote" entry in
  if entry.name == "" then
    std.fail_with "secondary provider name must not be empty"
  else if has_local == has_remote then
    std.fail_with "secondary provider '%{entry.name}' must specify exactly one of local or remote"
  else if !entry.mappings && !entry.content then
    std.fail_with "secondary provider '%{entry.name}' must enable mappings, content, or both"
  else if has_local && entry.content && !std.record.has_field "transfer" entry.local then
    std.fail_with "local content provider '%{entry.name}' requires a transfer policy"
  else if has_local && !entry.content && std.record.has_field "transfer" entry.local then
    std.fail_with "local mapping provider '%{entry.name}' must not specify a transfer policy"
  else if has_remote && std.array.length entry.remote.trusted_keys == 0 then
    std.fail_with "remote provider '%{entry.name}' requires at least one trusted key"
  else
    entry
in

let GlobalLimits = {
  per_host_default | Number | doc "Maximum concurrent downloads per host. Zero uses Bobr's default." | default = 0,
  max_connections | Number | doc "Maximum concurrent downloads. Zero uses Bobr's default." | default = 0,
  max_local_jobs | Number | doc "Maximum concurrent local acquisition jobs. Zero uses Bobr's default." | default = 0,
}
in

{
  ProgressPolicy = ProgressPolicyContract,
  SecondaryProvider = SecondaryProviderContract,
  include [ProviderCapabilities, GlobalLimits],
  LocalProviderBackend = LocalProviderBackendContract,
  RemoteProviderBackend = RemoteProviderBackendContract,
  validate_secondary_provider = check_secondary_provider,
  Jobs =
    std.contract.all_of [
      Number,
      std.contract.from_predicate (fun value => std.number.is_integer value && value >= 0),
    ],
  Limits =
    GlobalLimits
    & {
      per_host | { _ : Number } | doc "Download limits for specific hosts." | default = {},
    },
}
