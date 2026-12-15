# Repository administration

From a Bobr store, generate the configuration to write one executable
`repo-<name>.sh` for each remote selected in `build.providers`. The default
selection generates `repo-public.sh`. Previously generated scripts stay on
disk if their remotes are removed from the selection.

```sh
bobr-config --generate ./bobr.ncl
./repo-public.sh status
./repo-public.sh prepare
```

The script supports `init`, `prepare`, `publish`, `status`, and `gc`.
`prepare` uses the current directory as the store unless given `--store PATH`.
If it reports `candidate`, copy `candidate-master.public.cbor` and the script
to the signing host, then run `./repo-public.sh publish --candidate PATH`.
The script uses `aws-credentials` in `/home/amakarov/home/mbuild/.config/bobr`
with profile `bobr-public` or `bobr-potato` by default. `publish` also uses
`bobr-repository-signing.key.pem` from that directory.
