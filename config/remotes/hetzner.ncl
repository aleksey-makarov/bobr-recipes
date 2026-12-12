let register = import "remote.ncl" in
register {
  name = "public",
  host = "nbg1.your-objectstorage.com",
  bucket = "bobr",
  region = "nbg1",
  data_addressing = 'VirtualHosted,
  trusted_keys = ["bobr-recipes/config/remotes/signing-key-1.pub.pem"],
}
