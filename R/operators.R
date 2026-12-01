# Helper operator for NULL coalescing
`%||%` <- function(a, b) {
  return(
    if (is.null(a)) {
      b
    } else {
      a
    }
  )
}


#' @exportS3Method
str.stac_object <- function(object, ...) {
  fields <- unclass(object)
  attributes(fields) <- list(names = names(fields))
  utils::str(fields, ...)
  return(invisible(object))
}

#' Mark a value as a JSON array
#'
#' The writers serialise with jsonlite's `auto_unbox = TRUE`, which collapses a
#' length-1 atomic vector to a JSON scalar. That is right for the many STAC
#' fields that are single values, but wrong for the ones the spec types as
#' arrays: a collection with one keyword would emit `"keywords": "dem"` where
#' the schema demands `["dem"]`. Wrapping in a list forces the array form
#' regardless of length, since `auto_unbox` never unboxes a list.
#'
#' `NULL` passes through so callers can use it on optional fields without
#' guarding, and a value that is already a list is left alone.
#'
#' @examples
#' \dontrun{
#' # Without the helper, auto_unbox collapses a length-1 vector to a scalar,
#' # which the STAC schema rejects for array-typed fields
#' jsonlite::toJSON(list(keywords = "dem"), auto_unbox = TRUE)
#' #> {"keywords":"dem"}
#'
#' # Wrapping forces the array form, regardless of length
#' jsonlite::toJSON(list(keywords = as_json_array("dem")), auto_unbox = TRUE)
#' #> {"keywords":["dem"]}
#'
#' # Multi-element vectors serialise as arrays either way
#' jsonlite::toJSON(list(keywords = c("dem", "elevation")), auto_unbox = TRUE)
#' #> {"keywords":["dem","elevation"]}
#'
#' # Values that are already lists are returned unchanged
#' jsonlite::toJSON(list(keywords = as_json_array(list("dem"))), auto_unbox = TRUE)
#' #> {"keywords":["dem"]}
#'
#' # NULL passes through, so optional fields can be passed unconditionally
#' str(as_json_array(NULL))
#' #>  NULL
#' }
#' @keywords internal
as_json_array <- function(x) {
  if (is.null(x)) {
    return(NULL)
  }
  if (is.list(x)) {
    return(x)
  }
  return(as.list(x))
}


#' STAC Common Metadata fields that the spec types as JSON arrays. These may
#' appear on Item properties and on Asset objects, so both normalise them
#' through as_json_array() to stop a single value collapsing to a scalar.
#' Taken from basics.json (keywords, roles), instrument.json (instruments),
#' provider.json (providers) and bands.json (bands) in the item spec.
#'
#' @keywords internal
stac_common_array_fields <- c(
  "keywords",
  "roles",
  "instruments",
  "providers",
  "bands"
)

# Coerce every known array-typed Common Metadata field in a named list.
#
# @keywords internal
normalize_common_arrays <- function(x) {
  for (field in intersect(names(x), stac_common_array_fields)) {
    x[[field]] <- as_json_array(x[[field]])
  }
  return(x)
}

# Recursively reduce S3 metadata objects to their JSON-ready list forms.
# Named and unnamed lists retain their shape; atomic values pass through.
stac_to_nested_list <- function(x) {
  if (inherits(x, "stac_object")) {
    x <- as.list(x)
  }
  if (is.list(x)) {
    return(lapply(x, stac_to_nested_list))
  }
  return(x)
}

compact_nulls <- function(x) {
  return(x[!vapply(x, is.null, logical(1))])
}


# Attach band objects to an Item's properties or to one of its assets.
#
# STAC 1.1 replaced the per-extension `eo:bands` and `raster:bands` arrays with
# a single common `bands` array, whose objects carry prefixed fields from every
# extension that describes them. add_eo_extension() and add_raster_extension()
# therefore write to the same place, so bands already present are merged with
# the incoming ones field by field rather than overwritten. Merging only makes
# sense when both arrays describe the same bands, so a list of a different
# length replaces what was there.
#
# @keywords internal
set_bands <- function(item, bands, asset_key = NULL) {
  bands <- stac_plain_bands(bands)
  if (!is.null(asset_key)) {
    if (is.null(item$assets[[asset_key]])) {
      cli::cli_abort("Asset '{asset_key}' does not exist in item")
    }
    item$assets[[asset_key]]$extra_fields[["bands"]] <- merge_bands(
      item$assets[[asset_key]]$extra_fields[["bands"]],
      bands
    )
  } else {
    # STAC 1.1.0 core only allows `bands` in item `properties` when at least
    # one asset also declares `bands` (the item schema's if/then on `assets`),
    # so warn when the bands would land in properties with no asset bands
    asset_has_bands <- any(vapply(
      item$assets %||% list(),
      function(a) !is.null(a$extra_fields[["bands"]]),
      logical(1)
    ))
    if (!asset_has_bands) {
      cli::cli_warn(c(
        "Writing {.field bands} to item {.field properties}.",
        i = "STAC 1.1.0 only allows {.field properties$bands} when at least one asset also declares {.field bands}; otherwise the item fails core schema validation.",
        ">" = "Pass {.arg asset_key} to place the bands on an asset instead."
      ))
    }
    item$properties[["bands"]] <- merge_bands(
      item$properties[["bands"]],
      bands
    )
  }

  return(item)
}

# @keywords internal
merge_bands <- function(existing, bands) {
  if (is.null(existing) || length(existing) != length(bands)) {
    return(bands)
  }

  return(Map(
    function(old, new) {
      old <- stac_to_nested_list(old)
      new <- stac_to_nested_list(new)
      old[names(new)] <- new
      return(old)
    },
    existing,
    bands
  ))
}


# Guard against two children or two items in the same catalog sharing an id.
#
# write_stac() derives each output path from the object's id, so a repeated id
# means the second object overwrites the first file while both links survive,
# leaving a catalog whose links point twice at a single file. Catching it where
# the object is added keeps the error next to the mistake rather than
# surfacing it as silent data loss at write time.
#
# @keywords internal
check_duplicate_ids <- function(new_ids, existing_ids, what) {
  clashes <- intersect(new_ids, existing_ids)
  repeats <- unique(new_ids[duplicated(new_ids)])
  duplicates <- unique(c(clashes, repeats))

  if (length(duplicates) > 0) {
    cli::cli_abort(c(
      "Cannot add {what} with a duplicate id: {.val {duplicates}}.",
      "i" = "write_stac() names each file after the id, so the second would
             overwrite the first while both links remained.",
      ">" = "Use a unique id, or drop the duplicate."
    ))
  }

  return(invisible(NULL))
}
