let Remote = import "remote-type.ncl" in
{
  name = "potato",
  host = "192.168.0.169",
  port = 7070,
  bucket = "bobr",
  region = "us-east-1",
  data_addressing = 'PathStyle,
  ca_bundle = ".config/bobr/local-repository-ca.cert.pem",
} | Remote
