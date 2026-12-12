let register = import "remote.ncl" in
register {
  name = "potato",
  host = "192.168.0.169",
  port = 7070,
  bucket = "bobr",
  region = "us-east-1",
  data_addressing = 'PathStyle,
  trusted_keys_pem = [ import "signing-key-1.pub.pem" as 'Text],
  ca_bundle_pem = import "local-repository-ca.cert.pem" as 'Text,
}
