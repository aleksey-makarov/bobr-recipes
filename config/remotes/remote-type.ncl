{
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
  ca_bundle
    | String
    | doc "Path to a custom TLS CA bundle, relative to the store if needed."
    | optional,
}
