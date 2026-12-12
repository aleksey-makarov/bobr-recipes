let Module = import "../lib/module.ncl" in
let Remote = {
  name | String | doc "Name used to select this remote.",
  host | String | doc "DNS name or IP address of the HTTPS endpoint.",
  port
    | std.number.Nat
    | std.contract.from_predicate (fun port => port >= 1 && port <= 65535)
    | doc "Port of the HTTPS endpoint."
    | default
    = 443,
  bucket | String | doc "S3 bucket name.",
  region | String | doc "Region used to sign S3 requests.",
  data_addressing
    | [| 'VirtualHosted, 'PathStyle |]
    | doc "Placement of the bucket name in object download URLs.",
  trusted_keys_pem
    | Array String
    | doc "Trusted Ed25519 public keys for the repository master, in PEM format.",
  ca_bundle_pem
    | String
    | doc "Additional trusted TLS CA certificates in PEM format."
    | optional,
}
in

fun remote =>
  let remote | Remote = remote in
  {
    Schema.bobr.repositories.remotes | { _ : Remote } | not_exported | default = {},
    config.bobr.repositories.remotes."%{remote.name}" = remote,
  } | Module
