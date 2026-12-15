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
  trusted_keys_pem
    | Array String
    | doc "Trusted Ed25519 public keys for the repository master, in PEM format.",
  ca_bundle_pem
    | String
    | doc "Additional trusted TLS CA certificates in PEM format."
    | optional,

  # Derived URLs
  authority | not_exported =
    let address =
      if std.string.is_match ":" host && !std.string.is_match "^\\[" host then
        "[%{host}]"
      else
        host
    in
    if port == 443 then address else "%{address}:%{std.to_string port}",
  endpoint | String = "https://%{authority}",
  data_base_url | String =
    data_addressing
    |> match {
      'PathStyle => "%{endpoint}/%{bucket}/",
      'VirtualHosted =>
        if std.string.is_match ":" host then
          std.fail_with "Remote '%{name}' needs a DNS host for virtual-hosted addressing"
        else
          "https://%{bucket}.%{authority}/",
    },
  master_url | String = "%{data_base_url}master",
}
