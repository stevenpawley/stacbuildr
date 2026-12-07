# Two ways to attach a child catalog, and what write_stac() does to the link.
#
# add_child() puts an href on the link straight away and records that href in the
# "stac_child_hrefs" attribute. At write time update_catalog_links() drops exactly
# the recorded href and adds one link built from the output layout, so the custom
# href is replaced rather than left in place next to the new link.
#
# write_stac() derives a child's location from its id -- <path>/<child_id>/ --
# so a custom href can never be honored; the recorded href only exists so the
# stale link can be removed.

pkgload::load_all(".", quiet = TRUE)

parent <- stac_catalog(id = "parent", description = "Parent catalog")
child <- stac_catalog(id = "landsat", description = "Landsat")

# Example 1: the default href, "./landsat/catalog.json", already matches the
# layout, so it is replaced by an identical link -- one child link, pointing at
# the file written at landsat/catalog.json.
default <- parent |> 
  add_child(child)

# The href add_child() recorded, which is what the writer looks for
cat(attr(default, "stac_child_hrefs"), "\n")

write_stac(default, file.path(tempdir(), "default"), overwrite = TRUE)
cat(readLines(file.path(tempdir(), "default", "catalog.json")), sep = "\n")


# Example 2: an explicit href, "./subdir/landsat.json", is recorded, so the writer
# removes it and writes one link at landsat/catalog.json. The requested location
# is discarded.
explicit <- parent |> 
  add_child(child, href = "./subdir/landsat.json")

write_stac(explicit, file.path(tempdir(), "explicit"), overwrite = TRUE)
cat(readLines(file.path(tempdir(), "explicit", "catalog.json")), sep = "\n")


# Example 3: editing the href after add_child() breaks the record, so the edited
# link is not recognized and survives alongside the new one. The writer warns
# rather than emitting a link to a file it never writes.
edited <- parent |> 
  add_child(child)
edited$links[[1]]$href <- "./landsat/renamed.json"

write_stac(edited, file.path(tempdir(), "edited"), overwrite = TRUE)
cat(readLines(file.path(tempdir(), "edited", "catalog.json")), sep = "\n")