# Repository administration

Set `mk_script = true` on a `'Remote` entry in `build.providers` to generate
an executable `repo-<name>.sh` in the store. The flag defaults to `false`.
Disabling it leaves previously generated scripts on disk.

```nickel
build.providers = ['Remote { name = "public", mk_script = true }]
```

```sh
bobr-config --generate ./bobr.ncl
./repo-public.sh status
./repo-public.sh prepare
```

The script supports `init`, `prepare`, `publish`, `status`, and `gc`.
`prepare` uses the current directory as the store unless given `--store PATH`.
By default, `prepare` writes and `publish` reads `candidate-master.<name>.cbor`
in the current directory. Use `prepare --output PATH` to change the destination.

If `prepare` reports `candidate`, copy the candidate and the script to the
signing host. Use `publish --candidate PATH` to read the file from another
location.

```sh
./repo-public.sh publish --candidate /path/to/candidate-master.public.cbor
```

The script uses `aws-credentials` in `$HOME/.config/bobr`
with profile `bobr-public` or `bobr-potato` by default. `publish` also uses
`bobr-repository-signing.key.pem` from that directory.
