let Remote = import "remote.ncl" in
{
  name = "public",
  host = "nbg1.your-objectstorage.com",
  bucket = "bobr",
  region = "nbg1",
  data_addressing = 'VirtualHosted,
  trusted_keys_pem = [ import "signing-key-1.pub.pem" as 'Text],
} | Remote
