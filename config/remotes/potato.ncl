let register = import "remote.ncl" in
register {
  name = "potato",
  host = "192.168.0.169",
  port = 7070,
  bucket = "bobr",
  region = "us-east-1",
  data_addressing = 'PathStyle,
  trusted_keys = ["bobr-recipes/config/remotes/signing-key-1.pub.pem"],
  ca_bundle = "bobr-recipes/config/remotes/local-repository-ca.cert.pem",
}
