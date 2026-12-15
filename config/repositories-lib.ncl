let Module = import "lib/module.ncl" in
let Remote = import "remotes/remote.ncl" in

let Provider = [|
  'Remote {
    name | String | doc "Name of a registered remote repository." | default = "public",
    mappings | Bool | doc "Use authoritative BuildKey and ReuseKey mappings from this backend." | default = true,
    content | Bool | doc "Use verified object and fs-file content from this backend." | default = true,
    mk_script | Bool | doc "Generate repo-<name>.sh to administer this repository." | default = false,
  },
  'Local {
    store | String | doc "Read-only bobr store path, resolved relative to the store." | default = "../bobr-store",
    transfer
      | String
      | std.contract.from_predicate (fun policy => policy == "hardlink" || policy == "copy")
      | doc "Use `hardlink` on matching filesystems or `copy` for independent inodes."
      | default
      = "hardlink",
    mappings | Bool | doc "Use authoritative BuildKey and ReuseKey mappings from this backend." | default = true,
    content | Bool | doc "Use verified object and fs-file content from this backend." | default = true,
  }
|]
in

{
  include Provider,

  mk_remote_module = fun remote =>
    let remote | Remote = remote in
    {
      Schema.bobr.remotes | { _ : Remote } | not_exported | default = {},
      config.bobr.remotes."%{remote.name}" = remote,
    } | Module,
}
