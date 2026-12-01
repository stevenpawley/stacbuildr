# Restore the S3 classes of extension objects when reading STAC JSON ---------
#
# write_stac() serialises extension objects (table_column, raster_band, ...)
# to plain JSON through their as.list() methods, so read_stac() gets plain
# lists back. The helpers below rebuild the classed objects through their
# constructors, so a write/read round-trip preserves both the values and the
# classes. Revival is best-effort: an entry a constructor rejects (e.g. a
# foreign file carrying unexpected values) is kept as the plain parsed list
# rather than failing the whole read.

# JSON arrays of scalars parse with simplifyVector = FALSE as unnamed lists
# of length-1 atomics, while the constructors expect plain vectors (buckets,
# assets, roles, ...). Named lists are JSON objects and stay lists; mixed
# lists recurse element-wise.
#
# @keywords internal
flatten_json_scalars <- function(x) {
  if (!is.list(x)) {
    return(x)
  }
  if (!is.null(names(x))) {
    return(lapply(x, flatten_json_scalars))
  }
  if (
    length(x) > 0 &&
      all(vapply(
        x,
        function(e) is.atomic(e) && length(e) == 1L,
        logical(1)
      ))
  ) {
    return(unlist(x, use.names = FALSE))
  }
  return(lapply(x, flatten_json_scalars))
}

# as.list.raster_band() writes the raster-specific band fields with a
# `raster:` prefix, while raster_band() takes them as bare arguments. Map the
# prefixed JSON names back so the revived band carries e.g. $scale again.
#
# @keywords internal
raster_band_field_map <- c(
  "raster:sampling" = "sampling",
  "raster:bits_per_sample" = "bits_per_sample",
  "raster:spatial_resolution" = "spatial_resolution",
  "raster:scale" = "scale",
  "raster:offset" = "offset",
  "raster:histogram" = "histogram"
)

# @keywords internal
unprefix_raster_fields <- function(args) {
  for (prefixed in names(raster_band_field_map)) {
    bare <- unname(raster_band_field_map[[prefixed]])
    if (!is.null(args[[prefixed]]) && is.null(args[[bare]])) {
      args[[bare]] <- args[[prefixed]]
      args[[prefixed]] <- NULL
    }
  }
  return(args)
}

# Rebuild one parsed JSON object as its S3 class. Falls back to the plain
# list when the constructor rejects the entry.
#
# @keywords internal
revive_entry <- function(entry, constructor, prep = NULL) {
  if (!is.list(entry) || inherits(entry, "stac_object")) {
    return(entry)
  }
  return(tryCatch(
    {
      args <- flatten_json_scalars(entry)
      if (!is.null(prep)) {
        args <- prep(args)
      }
      do.call(constructor, args)
    },
    error = function(e) entry
  ))
}

# Revive every entry of a parsed JSON array (or object) of extension objects.
# Entry names are preserved as parsed, so a JSON array stays an unnamed list
# and re-serialises as an array.
#
# @keywords internal
revive_entry_list <- function(x, constructor, prep = NULL) {
  if (!is.list(x)) {
    return(x)
  }
  return(lapply(x, revive_entry, constructor = constructor, prep = prep))
}

# `bands` is STAC Common Metadata shared by the EO and Raster extensions, so
# the class is chosen from the declared extension URIs: raster when the
# Raster extension is present, eo otherwise.
#
# @keywords internal
revive_band_list <- function(x, stac_extensions) {
  if (!is.list(x)) {
    return(x)
  }
  extensions <- stac_extensions %||% character(0)
  if (any(grepl("/raster/", extensions, fixed = TRUE))) {
    return(revive_entry_list(x, raster_band, prep = unprefix_raster_fields))
  }
  return(revive_entry_list(x, eo_band))
}

# Rebuild the classed extension objects inside one parsed field dictionary
# (an Item's `properties` or an Asset's `extra_fields`).
#
# @keywords internal
restore_extension_classes <- function(fields, stac_extensions = NULL) {
  if (!is.list(fields)) {
    return(fields)
  }
  for (nm in names(fields)) {
    # Assign with [<- so a NULL value (e.g. "datetime": null) keeps its key
    # and position rather than dropping the field
    fields[nm] <- list(switch(
      nm,
      "bands" = revive_band_list(fields[[nm]], stac_extensions),
      "table:columns" = revive_entry_list(fields[[nm]], table_column),
      "classification:classes" = revive_entry_list(
        fields[[nm]],
        classification_class
      ),
      "classification:bitfields" = revive_entry_list(
        fields[[nm]],
        classification_bitfield,
        prep = function(e) {
          e$classes <- revive_entry_list(e$classes, classification_class)
          return(e)
        }
      ),
      "pc:schemas" = revive_entry_list(fields[[nm]], pc_schema),
      "pc:statistics" = revive_entry_list(fields[[nm]], pc_statistic),
      "cube:dimensions" = revive_entry_list(fields[[nm]], cube_dimension),
      "cube:variables" = revive_entry_list(fields[[nm]], cube_variable),
      "renders" = ,
      "render:objects" = revive_entry_list(fields[[nm]], render_object),
      "sci:publications" = revive_entry_list(
        fields[[nm]],
        scientific_publication
      ),
      fields[[nm]]
    ))
  }
  return(fields)
}

# Restore extension-object classes on a freshly read STAC object: in the
# Item's properties and in the extra_fields of every asset (Items) or
# collection/item asset (Collections), where asset_key placement writes them.
#
# @keywords internal
restore_read_classes <- function(x) {
  extensions <- x$stac_extensions %||% character(0)

  if (!is.null(x$properties)) {
    x$properties <- restore_extension_classes(x$properties, extensions)
  }

  revive_assets <- function(assets) {
    if (is.null(assets)) {
      return(assets)
    }
    return(lapply(assets, function(a) {
      if (is.list(a) && !is.null(a$extra_fields)) {
        a$extra_fields <- restore_extension_classes(a$extra_fields, extensions)
      }
      return(a)
    }))
  }

  if (!is.null(x$assets)) {
    x$assets <- revive_assets(x$assets)
  }
  if (!is.null(x$item_assets)) {
    # item_assets read from JSON are plain lists with the extension fields at
    # the top level rather than nested in extra_fields
    x$item_assets <- lapply(x$item_assets, function(a) {
      if (inherits(a, "stac_asset")) {
        a$extra_fields <- restore_extension_classes(a$extra_fields, extensions)
        return(a)
      }
      return(restore_extension_classes(a, extensions))
    })
  }
  return(x)
}
