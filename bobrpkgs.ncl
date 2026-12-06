# Public entry point for the Bobr package set: `Array Overlay -> RecipeSet`.
#
# Usage:
# - `(import "bobrpkgs.ncl") []`
#   builds the default fixed-point package set with no overlays.
# - `(import "bobrpkgs.ncl") [overlay1, overlay2]`
#   builds the same package set, then applies overlays in order.
#
# Each overlay is called as `overlay final prev`, where:
# - `final` is the final package set after all overlays
# - `prev` is the package set after the previous overlay step
#
# `config.ncl` uses the final package set to resolve the selected recipes
# before passing them to `request.ncl`. `bin/bobr-list-pkgs.sh` lists the
# attributes of the same package set.
#
# Do not run `nickel export` on `(import "bobrpkgs.ncl") []` directly. Exporting
# the complete package set serializes the entire fixed-point recipe graph and
# can exhaust system memory. Use `std.record.fields`, `bin/bobr-list-pkgs.sh`,
# or `request.ncl` for targeted inspection.
let base_modules =
  (import "pkgs/pkgs.ncl")
  @ [
    # Aggregate artifact and test targets
    import "tests/world.ncl",
    import "tests/tests.ncl",

    # Linux
    import "linux/linux.ncl",
    import "linux/initrd.ncl",

    # OCI images
    import "oci/image.ncl",
    import "oci/rootfs.ncl",

    # OS images
    import "os/base-filesystem.ncl",
    import "os/qemu_image.ncl",
    import "os/qemu_weston_image.ncl",
    import "os/qemu_gnome_image.ncl",

    # Host-side launcher and application bundles
    import "host-bundles/bobr-bundle-launcher/bobr-bundle-launcher.ncl",
    import "host-bundles/host-bundle-mc.ncl",
    import "host-bundles/host-bundle-test-mesa.ncl",
    import "host-bundles/host-bundle-qemu.ncl",
  ]
in

let replace_fields = fun base =>
  fun patch =>
    let patch_fields = std.record.fields patch in

    let base_without_patch =
      std.array.fold_left
        (fun acc field =>
          if std.record.has_field field acc then
            std.record.remove field acc
          else
            acc
        )
        base
        patch_fields
    in

    base_without_patch & patch
in

fun overlays =>
  let rec final =
    let base =
      std.array.fold_left
        (fun acc module => acc & (module final))
        {}
        base_modules
    in

    std.array.fold_left
      (fun prev overlay => replace_fields prev (overlay final prev))
      base
      overlays
  in

  final
