# Runtime metadata stays on the raw recipe. Validate only direct names and
# reasons: forcing the package records themselves would unfold the recipe DAG.
let Justified = {
  package | Dyn,
  reason | String,
}
in
let Deps = {
  build | Array Dyn,
  runtime | Array Dyn,
  runtime_justified | Array Justified | default = [],
}
in
let justified = fun node =>
  std.record.get_or "runtime_justified" [] node.deps | Array Justified
in
let packages = fun node =>
  if !std.record.has_field "deps" node then
    []
  else
    let extra =
      std.array.map
        (fun entry =>
          if std.string.trim entry.reason == "" then
            std.fail_with "empty runtime justification for %{node.name} -> %{entry.package.name}"
          else
            entry.package
        )
        (justified node)
    in
    let direct = node.deps.runtime @ extra in
    let seen =
      std.array.fold_left
        (fun acc dep =>
          if std.record.has_field dep.name acc then
            std.fail_with "duplicate runtime dependency: %{node.name} -> %{dep.name}"
          else
            std.record.insert dep.name true acc
        )
        {}
        direct
    in
    std.seq seen direct
in
{
  include [Deps, packages],
  # Only the aggregate audit consumes this projection. In particular, do not
  # put reasons in the per-package checker configs or in builder inputs.
  justifications = fun node =>
    std.array.map
      (fun entry =>
        {
          subject = node.name,
          dependency = entry.package.name,
          reason = entry.reason,
        }
      )
      (justified node),
}
