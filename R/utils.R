# Internal plumbing shared across the package.
#
# This file collects three kinds of helpers that every other file relies on:
#   1. JSON array / nested-list normalisation (as_json_array, flatten_json_scalars,
#      stac_to_nested_list, ...),
#   2. the bundled extension registry and its URI handling, and
#   3. small shared guards and mutation helpers (compact_nulls, attach_bands,
#      check_duplicate_ids, ...).
# Keeping them together avoids a scattering of one-function utility files.

# Extension sub-objects are stored as plain lists ---------------------------
#
# STAC JSON carries values, not R classes: nothing in the file describes which
# constructor produced an object. stacbuildr stores the objects that live inside
# an extension field (eo:bands, table:columns, classification:classes, etc.)
# deliberately as plain lists so that a write/read round-trip is lossless:
# reading from a JSON doesn't require inference to convert them back into S3
# classes so there is nothing to get wrong.
#
# Every extension sub-object uses its constructor's argument names as its JSON
# field names, so no renaming is needed in either direction.

#' Collapse parsed JSON arrays of scalars into plain vectors
#'
#' JSON arrays parse (with `simplifyVector = FALSE`) as unnamed lists of
#' length-1 atomics, while connectors and constructors expect plain vectors
#' (buckets, coordinates, ...). This walks a parsed value recursively and
#' unlists only arrays that are provably safe to collapse.
#'
#' @details
#' Three guards prevent mangling:
#'
#' * Named lists are JSON objects, not arrays, and are never unlisted.
#' * Arrays of mixed types are never unlisted, so no element is silently
#'   coerced (see `stac_homogeneous_scalars()`).
#' * A single-element array is left as a list: that is how the writers mark a
#'   value that must not be unboxed (see [as_json_array()]), so keeping it
#'   makes the read form match the form a writer stores.
#'
#' @param x A parsed JSON value (nested lists of atomics), e.g. the
#'   `properties` of a parsed STAC Item.
#'
#' @return `x` with unnamed lists of homogeneous length-1 atomics replaced by
#'   the corresponding vector; everything else unchanged.
#'
#' @noRd
#' @examples
#' flatten_json_scalars(list(bbox = list(0, 0, 10, 10)))
#' flatten_json_scalars(list(links = list(list(href = "a.json", rel = "child"))))
#' flatten_json_scalars(list(mixed = list("a", 1)))
#' flatten_json_scalars(list(single = list(42)))
flatten_json_scalars <- function(x) {
  if (is.null(x) || !is.list(x)) {
    return(x)
  }
  if (!is.null(names(x))) {
    return(lapply(x, flatten_json_scalars))
  }
  if (length(x) > 1L && stac_homogeneous_scalars(x)) {
    return(unlist(x, use.names = FALSE))
  }
  return(lapply(x, flatten_json_scalars))
}

#' Check that an unnamed list unlists to a lossless vector
#'
#' TRUE when every element is a single atomic value and all of them are the
#' same kind of value, so that [unlist()] cannot coerce anything. Integers and
#' doubles count as one kind: a JSON number does not distinguish them.
#'
#' @param x A list.
#'
#' @return A length-1 logical value.
#'
#' @noRd
#' @examples
#' stac_homogeneous_scalars(list(0, 0, 10, 10))
#' stac_homogeneous_scalars(list(1, "a"))
#' stac_homogeneous_scalars(list(1L, 1.5))
#' stac_homogeneous_scalars(list(c(1, 2), 3))
stac_homogeneous_scalars <- function(x) {
  kinds <- vapply(
    x,
    function(e) {
      if (!is.atomic(e) || length(e) != 1L) {
        return(NA_character_)
      }
      kind <- class(e)[1]
      return(if (kind %in% c("integer", "numeric")) "number" else kind)
    },
    character(1)
  )
  return(!anyNA(kinds) && length(unique(kinds)) == 1L)
}

# Validate known fields through the constructor, then keep its normalized form
# only for fields supplied by the caller. Extra fields must not participate in
# R's partial argument matching, and omitted constructor defaults must not be
# introduced into parsed objects.
#
# @keywords internal
validate_extension_subobject <- function(x, constructor, what) {
  if (!is.list(x)) {
    cli::cli_abort(c(
      "Expected a {.field {what}} list, not {.cls {class(x)}}.",
      i = "Build one with {.fn {what}}."
    ))
  }

  nms <- names(x)
  if (
    length(x) > 0L &&
      (is.null(nms) || anyNA(nms) || any(!nzchar(nms)) || anyDuplicated(nms))
  ) {
    cli::cli_abort("A {what} object must have unique, non-empty field names.")
  }

  formals <- names(formals(constructor))
  known <- setdiff(formals, "...")
  extra <- setdiff(nms, known)
  if (length(extra) && !"..." %in% formals) {
    cli::cli_abort("Unknown {what} field{?s}: {.val {extra}}.")
  }

  args <- x[intersect(nms, known)]
  array_fields <- extension_vector_fields(constructor)
  for (field in intersect(names(args), names(array_fields))) {
    args[field] <- list(stac_array_to_vector(
      args[[field]],
      array_fields[[field]]
    ))
  }
  normalized <- do.call(constructor, args)
  for (field in names(args)) {
    if (field %in% names(normalized)) {
      x[field] <- normalized[field]
    } else if (is.null(x[[field]])) {
      x[field] <- NULL
    } else {
      cli::cli_abort(
        "Field {.field {field}} is not valid for this {what} object."
      )
    }
  }
  if (identical(constructor, cube_variable) && !"dimensions" %in% nms) {
    x["dimensions"] <- normalized["dimensions"]
  }
  return(stac_to_nested_list(x))
}

# Known JSON arrays use vectors as constructor inputs. Empty parsed arrays need
# a field-specific type; mixed scalar arrays must not be silently coerced.
# @keywords internal
stac_array_to_vector <- function(x, empty = "logical") {
  if (is.list(x)) {
    if (!is.null(names(x))) {
      cli::cli_abort("An array cannot be a named object.")
    }
    if (length(x) == 0L) {
      return(vector(empty, 0L))
    }
    if (!stac_homogeneous_scalars(x)) {
      cli::cli_abort("An array must contain values of the same scalar type.")
    }
    return(unlist(x, use.names = FALSE))
  }
  return(x)
}

extension_vector_fields <- function(constructor) {
  if (identical(constructor, classification_bitfield)) {
    return(c(roles = "character"))
  }
  if (identical(constructor, cube_dimension)) {
    return(c(axes = "character", geometry_types = "character"))
  }
  if (identical(constructor, cube_variable)) {
    return(c(dimensions = "character"))
  }
  if (identical(constructor, raster_histogram)) {
    return(c(buckets = "integer"))
  }
  return(character())
}

# Validate a list of extension sub-objects, e.g. `classes` for
# add_classification_extension(). Users can pass either the package's
# constructor output (e.g. classification_class()) or plain lists straight
# from JSON. Each entry is checked by running it through `constructor`
# (see validate_extension_subobject()), so the JSON form is validated by the
# same code as the constructor's own output -- no renaming is needed because
# JSON field names and constructor argument names coincide. If an entry is
# bad, the error says which one, e.g. 'classes[[3]]' is not a valid
# classification_class object. The entries are returned in the nested-list
# form used for storage and serialisation.
#
# Each extension file calls this directly with its constructor and the names
# used in messages. `named = TRUE` is for dictionaries keyed by name (e.g.
# cube:dimensions) rather than arrays: keys must be unique and non-empty, and
# are kept in the result.
#
# @keywords internal
validate_extension_objects <- function(
  x,
  constructor,
  arg,
  what,
  allow_null = TRUE,
  named = FALSE
) {
  if (is.null(x)) {
    if (allow_null) {
      return(NULL)
    }
    cli::cli_abort(
      "'{arg}' must be a non-empty list of {what} objects or lists."
    )
  }
  if (named) {
    if (!is.list(x) || length(x) == 0) {
      cli::cli_abort("'{arg}' must be a non-empty named list")
    }
    nms <- names(x)
    if (is.null(nms) || any(nms == "") || any(is.na(nms))) {
      cli::cli_abort("'{arg}' must be a fully named list")
    }
    if (any(duplicated(nms))) {
      cli::cli_abort("'{arg}' must not contain duplicate names")
    }
  }
  if (!is.list(x) || length(x) == 0) {
    cli::cli_abort(
      "'{arg}' must be a non-empty list of {what} objects or lists."
    )
  }

  for (i in seq_along(x)) {
    if (!is.list(x[[i]])) {
      cli::cli_abort("'{arg}[[{i}]]' is not a valid {what} object.")
    }
    x[[i]] <- tryCatch(
      validate_extension_subobject(x[[i]], constructor, what),
      error = function(e) {
        cli::cli_abort(c(
          "'{arg}[[{i}]]' is not a valid {what} object.",
          x = conditionMessage(e)
        ))
      }
    )
  }

  if (!named) {
    x <- unname(x)
  }
  return(stac_to_nested_list(x))
}
# Registry of the STAC extensions bundled with stacbuildr: each extension's
# short name (the path segment in its stac-extensions.github.io schema URI)
# mapped to the schema version this package targets. The add_*_extension()
# functions declare their schema via add_stac_extension(), which reads this
# table, so a version bump is a one-line change here.
stac_extension_registry <- c(
  classification = "v2.0.0",
  datacube = "v2.3.0",
  eo = "v1.1.0",
  projection = "v2.1.0",
  raster = "v1.1.0",
  scientific = "v1.0.0",
  table = "v1.3.0"
)


# Schema URI for a bundled extension; `version` overrides the registry
# default. An unknown name aborts so a typo fails loudly instead of writing
# a wrong URI.
extension_schema_uri <- function(name, version = NULL) {
  if (!name %in% names(stac_extension_registry)) {
    cli::cli_abort(c(
      "Unknown stacbuildr extension: {.val {name}}.",
      i = "Known extensions: {.val {names(stac_extension_registry)}}."
    ))
  }
  version <- version %||% stac_extension_registry[[name]]
  return(paste0(
    "https://stac-extensions.github.io/",
    name,
    "/",
    version,
    "/schema.json"
  ))
}


# Declare a bundled extension on a STAC object: appends its schema URI to
# `stac_extensions` (at most once). Works on items and collections alike,
# since both carry the field.
add_stac_extension <- function(x, name, version = NULL) {
  return(declare_stac_extension_uri(
    x,
    name,
    extension_schema_uri(name, version)
  ))
}


# An empty fragment points to the same document, but the schemas require
# the canonical declaration without it.
canonical_extension_uri <- function(uri) {
  return(sub("^([^#]*schema\\.json)#$", "\\1", uri))
}


stac_extension_uris <- function(extensions, name) {
  return(grep(
    paste0(
      "^https?://stac-extensions\\.github\\.io/",
      name,
      "/[^/?#]+/schema\\.json([?#].*)?$"
    ),
    canonical_extension_uri(extensions),
    value = TRUE
  ))
}


# Use a known URI when copying fields rather than writing new ones.
declare_stac_extension_uri <- function(x, name, uri) {
  if (name %in% c("eo", "raster")) {
    conflicts <- setdiff(stac_extension_uris(x$stac_extensions, name), uri)
    if (length(conflicts) > 0L) {
      cli::cli_abort(c(
        "Cannot declare {.val {uri}} alongside conflicting {name} declarations: {.val {conflicts}}.",
        i = "Migrate the {name} fields and their schema declaration together before retrying."
      ))
    }
    extensions <- x$stac_extensions
    existing <- canonical_extension_uri(extensions) %in% uri
    if (any(existing)) {
      extensions[existing] <- uri
      x$stac_extensions <- extensions[!existing | !duplicated(extensions)]
      return(x)
    }
  }

  if (is.null(x$stac_extensions)) {
    x$stac_extensions <- character(0)
  }
  if (!uri %in% x$stac_extensions) {
    x$stac_extensions <- c(x$stac_extensions, uri)
  }
  return(x)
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
  return(unname(as.list(x)))
}


#' STAC Common Metadata fields that the spec types as JSON arrays. These may
#' appear on Item properties and on Asset objects, so both normalise them
#' through as_json_array() to stop a single value collapsing to a scalar.
#' Taken from basics.json (keywords, roles), instrument.json (instruments)
#' and provider.json (providers) in the item spec.
#'
#' @keywords internal
stac_common_array_fields <- c(
  "keywords",
  "roles",
  "instruments",
  "providers"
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
# Each band-level extension owns its own array field, so there is no merging:
# the incoming list of validated bands replaces whatever the field held.
#
# @keywords internal
attach_bands <- function(
  item,
  bands,
  asset_key = NULL,
  field = "eo:bands",
  constructor = eo_band
) {
  bands <- validate_bands(bands, constructor = constructor)
  attach_fields(item, setNames(list(bands), field), asset_key)
}


# Attach extension fields to an Item's properties or to one of its assets.
#
# `fields` is a named list of values already in storage form; each name is a
# STAC field like "classification:classes". Values are written as-is, so an
# existing field is replaced. When `asset_key` is given the fields go to that
# asset's `extra_fields`, otherwise to the item's `properties`.
#
# @keywords internal
attach_fields <- function(item, fields, asset_key = NULL) {
  if (!is.null(asset_key) && is.null(item$assets[[asset_key]])) {
    cli::cli_abort("Asset '{asset_key}' does not exist in item")
  }
  target <- if (is.null(asset_key)) {
    item$properties
  } else {
    item$assets[[asset_key]]$extra_fields
  }
  for (field_name in names(fields)) {
    target[[field_name]] <- fields[[field_name]]
  }
  if (is.null(asset_key)) {
    item$properties <- target
  } else {
    item$assets[[asset_key]]$extra_fields <- target
  }
  item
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
