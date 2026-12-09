let Remote = import "remote-type.ncl" in
{
  name = "public",
  host = "nbg1.your-objectstorage.com",
  bucket = "bobr",
  region = "nbg1",
  data_addressing = 'VirtualHosted,
} | Remote
