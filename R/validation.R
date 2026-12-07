#' Validate a STAC Object
#'
#' @description
#' Validates a STAC Catalog, Collection, or Item against the STAC specification.
#' Checks for required fields, proper structure, and valid values. This is a
#' fast, offline, hand-written validator; it checks selected rules, including
#' requirements not enforced by the published JSON schemas:
#'
#' * GeoJSON geometry correctness per RFC 7946: position arity, finite
#'   numbers, WGS 84 longitude/latitude ranges, linear-ring closure, and
#'   minimum position counts. The official `geojson.org` schema used by
#'   `validate_stac_schema()` checks structure but *not* ring closure or
#'   coordinate ranges, so an unclosed ring or a longitude of 200 passes
#'   schema validation but is caught here.
#' * `bbox` must contain the geometry (a bbox is the bounding box of the
#'   geometry per RFC 7946 section 5), with antimeridian-crossing bboxes
#'   (west > east) handled correctly.
#' * `properties$datetime` / `start_datetime` / `end_datetime` (and
#'   `created` / `updated`) must be valid RFC 3339 UTC timestamps, and a
#'   range must not end before it starts.
#' * `stac_version` must be a well-formed version string; versions other than
#'   the 1.1.0 targeted by this package produce a warning.
#' * link and asset `href` values must be non-empty strings without
#'   whitespace or control characters (the schemas' `iri` formats are not
#'   enforced by ajv, so schema validation never checks href shape).
#' * STAC 1.1 Item `properties$bands` is allowed only if an Item asset has
#'   the exact `bands` key. Core `bands` arrays on Item properties, Item and
#'   Collection assets, and Collection `item_assets` are checked for shape,
#'   `name`, and fields from the common data-values schema. Empty arrays are
#'   allowed; empty band objects are rejected by the specification prose even
#'   though the schema permits them. Item Asset templates may not have `href`.
#'   This check does not validate band extension fields, other common metadata
#'   in bands, or all Item Asset template requirements.
#'   The Item-level placement check follows the published 1.1 schema, whose
#'   condition differs from the wording in the STAC asset documentation.
#' * Item `properties$eo:bands` is allowed only if an Item asset has the exact
#'   `eo:bands` key, mirroring the EO v1.1.0 if/then. Like the core rule, this
#'   tests key presence rather than validity, so it is looser than
#'   `add_eo_extension()`, which also requires the asset's bands to validate.
#'   EO band objects themselves are not shape-checked here; use
#'   [validate_stac_schema()] for that.
#'
#' For authoritative validation against the exact JSON Schemas that define
#' the specification, use [validate_stac_schema()] (requires network access).
#'
#' @param stac_object A STAC object (catalog, collection, or item).
#' @param strict (logical, optional) If TRUE, enforces stricter validation including
#'   recommended fields. Default is FALSE.
#'
#' @return A `stac_validation` S3 object with properties:
#'   * `valid`: Logical indicating if the object is valid
#'   * `errors`: Character vector of error messages (empty if valid)
#'   * `warnings`: Character vector of warning messages for missing recommended fields
#'
#' @export
validate_stac <- function(stac_object, strict = FALSE) {
  return(
    if (inherits(stac_object, "stac_item")) {
      validate_item(stac_object)
    } else if (inherits(stac_object, "stac_collection")) {
      validate_collection(stac_object, strict)
    } else if (inherits(stac_object, "stac_catalog")) {
      validate_catalog(stac_object, strict)
    } else {
      new_stac_validation(
        errors = "Object must be a stac_catalog, stac_collection, or stac_item"
      )
    }
  )
}


# Result returned by every validator.
stac_validation <- function(
  errors = character(),
  warnings = character(),
  valid = NULL
) {
  object <- list(
    valid = valid %||% (length(errors) == 0L),
    errors = errors,
    warnings = warnings
  )
  rlang::check_bool(object$valid, arg = "valid")
  check_character_vector(object$errors, "errors")
  check_character_vector(object$warnings, "warnings")
  class(object) <- c("stac_validation", "stac_object")
  return(object)
}

#'
#' @exportS3Method
as.list.stac_validation <- function(x, ...) {
  return(list(valid = x$valid, errors = x$errors, warnings = x$warnings))
}

new_stac_validation <- function(
  errors = character(),
  warnings = character(),
  valid = NULL
) {
  return(stac_validation(errors = errors, warnings = warnings, valid = valid))
}


#' Print method for STAC validation results
#'
#' @param x A validation result from [validate_stac()] or
#'   [validate_stac_schema()].
#' @param ... Additional arguments (ignored).
#'
#' @return `x`, invisibly.
#'
#' @noRd
#'
#' @exportS3Method
print.stac_validation <- function(x, ...) {
  cat(cli::style_bold(cli::col_cyan("<STAC Validation>")), "\n", sep = "")

  if (isTRUE(x$valid)) {
    cat(
      glue::glue(
        "  {cli::col_green(stac_sym('tick'))} {cli::col_green('valid')}"
      ),
      "\n",
      sep = ""
    )
  } else {
    stac_print_issues(x$errors, "error", stac_sym("cross"), cli::col_red)
  }

  # warnings are reported whether or not the object is valid
  stac_print_issues(x$warnings, "warning", stac_sym("info"), cli::col_yellow)

  return(invisible(x))
}

# One "<symbol> N errors" heading followed by a numbered list.
stac_print_issues <- function(issues, label, symbol, style) {
  if (length(issues) == 0) {
    return(invisible(NULL))
  }

  n_issues <- length(issues)
  heading <- glue::glue("{n_issues} {label}{if (n_issues == 1L) '' else 's'}")
  cat(glue::glue("  {style(symbol)} {style(heading)}"), "\n", sep = "")

  width <- nchar(as.character(n_issues))
  for (i in seq_along(issues)) {
    num <- cli::col_silver(formatC(i, width = width, format = "d"))
    issue <- stac_truncate(issues[[i]], stac_avail(9L + width))
    cat(glue::glue("      {num}. {issue}"), "\n", sep = "")
  }
  return(invisible(NULL))
}


# TRUE when x is exactly one non-NA, non-empty string.  Used instead of
# nchar(x) == 0 so that non-character input (e.g. a list) is reported as a
# validation error rather than crashing nchar().
#
# @keywords internal
is_nonempty_string <- function(x) {
  return(
    is.character(x) && length(x) == 1L && !is.na(x) && nzchar(x)
  )
}


# Check the stac_version field shared by all three object types.
# Returns a list(errors, warnings): a malformed version is an error, and a
# well-formed version other than the one this package targets (1.1.0) is a
# warning, matching the constructor's warn_unsupported_stac_version().
#
# @keywords internal
validate_stac_version_field <- function(stac_version) {
  if (is.null(stac_version)) {
    return(list(
      errors = "Field 'stac_version' is required",
      warnings = character()
    ))
  }
  if (
    !is.character(stac_version) ||
      length(stac_version) != 1L ||
      is.na(stac_version) ||
      !nzchar(stac_version)
  ) {
    return(list(
      errors = "Field 'stac_version' must be a single non-empty string",
      warnings = character()
    ))
  }
  if (!grepl("^[0-9]+\\.[0-9]+\\.[0-9]+(-[0-9A-Za-z.-]+)?$", stac_version)) {
    return(list(
      errors = as.character(glue::glue(
        "Field 'stac_version' ('{stac_version}') is not a valid version ",
        "string (expected e.g. '1.1.0')"
      )),
      warnings = character()
    ))
  }
  warnings <- character()
  if (!identical(stac_version, "1.1.0")) {
    warnings <- as.character(glue::glue(
      "stac_version '{stac_version}' is not the version this package ",
      "targets ('1.1.0'); the object may not validate against the ",
      "1.1.0 JSON schema"
    ))
  }
  return(list(errors = character(), warnings = warnings))
}


#' Validate STAC Catalog
#'
#' @noRd
validate_catalog <- function(catalog, strict = FALSE) {
  errors <- character()
  warnings <- character()

  # Check required fields
  if (
    !is.character(catalog$type) ||
      length(catalog$type) != 1L ||
      is.na(catalog$type) ||
      catalog$type != "Catalog"
  ) {
    errors <- c(errors, "Field 'type' must be 'Catalog'")
  }

  version <- validate_stac_version_field(catalog$stac_version)
  errors <- c(errors, version$errors)
  warnings <- c(warnings, version$warnings)

  if (!is_nonempty_string(catalog$id)) {
    errors <- c(
      errors,
      "Field 'id' is required and must be a non-empty string"
    )
  }

  if (!is_nonempty_string(catalog$description)) {
    errors <- c(
      errors,
      "Field 'description' is required and must be a non-empty string"
    )
  }

  if (is.null(catalog$links)) {
    errors <- c(errors, "Field 'links' is required (can be empty list)")
  } else if (!is.list(catalog$links)) {
    errors <- c(errors, "Field 'links' must be a list")
  }

  # Validate links
  if (!is.null(catalog$links) && length(catalog$links) > 0) {
    link_errors <- validate_links(catalog$links)
    errors <- c(errors, link_errors)
  }

  # Check recommended fields
  if (strict && is.null(catalog$title)) {
    warnings <- c(warnings, "Field 'title' is recommended")
  }

  # Validate stac_extensions if present
  if (!is.null(catalog$stac_extensions)) {
    if (!is.character(catalog$stac_extensions)) {
      errors <- c(errors, "Field 'stac_extensions' must be an array of strings")
    }
  }

  return(new_stac_validation(errors = errors, warnings = warnings))
}


#' Validate STAC Collection
#'
#' @noRd
validate_collection <- function(collection, strict = FALSE) {
  errors <- character()
  warnings <- character()

  # Check required fields
  if (
    !is.character(collection$type) ||
      length(collection$type) != 1L ||
      is.na(collection$type) ||
      collection$type != "Collection"
  ) {
    errors <- c(errors, "Field 'type' must be 'Collection'")
  }

  version <- validate_stac_version_field(collection$stac_version)
  errors <- c(errors, version$errors)
  warnings <- c(warnings, version$warnings)

  if (!is_nonempty_string(collection$id)) {
    errors <- c(
      errors,
      "Field 'id' is required and must be a non-empty string"
    )
  }

  if (!is_nonempty_string(collection$description)) {
    errors <- c(
      errors,
      "Field 'description' is required and must be a non-empty string"
    )
  }

  if (!is_nonempty_string(collection$license)) {
    errors <- c(
      errors,
      "Field 'license' is required and must be a non-empty string"
    )
  }

  # Validate extent
  if (is.null(collection$extent)) {
    errors <- c(errors, "Field 'extent' is required")
  } else {
    extent_errors <- validate_extent(collection$extent)
    errors <- c(errors, extent_errors)
  }

  if (is.null(collection$links)) {
    errors <- c(errors, "Field 'links' is required (can be empty array)")
  } else if (!is.list(collection$links)) {
    errors <- c(errors, "Field 'links' must be an array")
  }

  # Validate links
  if (!is.null(collection$links) && length(collection$links) > 0) {
    link_errors <- validate_links(collection$links)
    errors <- c(errors, link_errors)
  }

  # Check recommended fields
  if (strict) {
    if (is.null(collection$title)) {
      warnings <- c(warnings, "Field 'title' is recommended")
    }
    if (is.null(collection$keywords)) {
      warnings <- c(warnings, "Field 'keywords' is recommended")
    }
    if (is.null(collection$providers)) {
      warnings <- c(warnings, "Field 'providers' is recommended")
    }
  }

  # Validate providers if present
  if (!is.null(collection$providers)) {
    provider_errors <- validate_providers(collection$providers)
    errors <- c(errors, provider_errors)
  }

  # Validate collection-level assets if present
  if (!is.null(collection$assets)) {
    if (!is.list(collection$assets)) {
      errors <- c(errors, "Field 'assets' must be an object")
    } else if (length(collection$assets) > 0L) {
      asset_errors <- validate_assets(collection$assets)
      errors <- c(errors, asset_errors)
    }
  }

  extra_fields <- unclass(collection)[["extra_fields"]]
  if (has_validation_field(extra_fields, "item_assets")) {
    errors <- c(
      errors,
      validate_item_asset_templates(extra_fields[["item_assets"]])
    )
  }

  return(new_stac_validation(errors = errors, warnings = warnings))
}


#' Validate STAC Item
#'
#' @noRd
validate_item <- function(item) {
  errors <- character()
  warnings <- character()

  # Check required fields
  if (
    is.null(item$type) ||
      !is.character(item$type) ||
      length(item$type) != 1L ||
      item$type != "Feature"
  ) {
    errors <- c(errors, "Field 'type' must be 'Feature'")
  }

  version <- validate_stac_version_field(item$stac_version)
  errors <- c(errors, version$errors)
  warnings <- c(warnings, version$warnings)

  if (
    !is.character(item$id) ||
      length(item$id) != 1L ||
      is.na(item$id) ||
      !nzchar(item$id)
  ) {
    errors <- c(errors, "Field 'id' is required and must be a non-empty string")
  }

  # Validate geometry and bbox
  if (!is.null(item$geometry)) {
    geom_errors <- validate_geometry(item$geometry)
    errors <- c(errors, geom_errors)

    if (is.null(item$bbox)) {
      errors <- c(errors, "Field 'bbox' is required when geometry is not null")
    } else {
      bbox_errors <- bbox_errors(item$bbox)
      errors <- c(errors, bbox_errors)
      # A bbox is the bounding box of the geometry (RFC 7946 section 5), so
      # every geometry position must lie inside it.
      if (length(bbox_errors) == 0L && length(geom_errors) == 0L) {
        errors <- c(
          errors,
          validate_bbox_covers_geometry(item$bbox, item$geometry)
        )
      }
    }
  } else {
    if (!is.null(item$bbox)) {
      errors <- c(errors, "Field 'bbox' is prohibited when geometry is null")
    }
  }

  # Validate properties
  if (is.null(item$properties)) {
    errors <- c(errors, "Field 'properties' is required")
  } else {
    prop_errors <- validate_item_properties(item$properties)
    errors <- c(errors, prop_errors)
    # Both the core rule in item.json and the EO v1.1.0 if/then gate bands on
    # Item properties behind a bands key on at least one Item asset.
    for (field in c("bands", "eo:bands")) {
      if (
        has_validation_field(item$properties, field) &&
          !any_asset_has_band_field(item[["assets"]], field)
      ) {
        errors <- c(
          errors,
          paste0(
            "Field 'properties$",
            field,
            "' is only allowed when at least one Item asset has a '",
            field,
            "' key"
          )
        )
      }
    }
  }

  if (is.null(item$links)) {
    errors <- c(errors, "Field 'links' is required (can be empty array)")
  } else if (!is.list(item$links)) {
    errors <- c(errors, "Field 'links' must be an array")
  }

  if (is.null(item$assets)) {
    errors <- c(errors, "Field 'assets' is required (can be empty object)")
  } else if (!is.list(item$assets)) {
    errors <- c(errors, "Field 'assets' must be an object")
  }

  # Validate links
  if (!is.null(item$links) && length(item$links) > 0) {
    link_errors <- validate_links(item$links)
    errors <- c(errors, link_errors)
  }

  # Validate assets
  if (is.list(item$assets) && length(item$assets) > 0) {
    asset_errors <- validate_assets(item$assets)
    errors <- c(errors, asset_errors)
  }

  return(new_stac_validation(errors = errors, warnings = warnings))
}


# Check a link/asset href value.  Returns NULL when acceptable, otherwise an
# error message fragment.  The published STAC schemas annotate hrefs with
# the "iri"/"iri-reference" formats, which ajv does not implement (see
# suppress_unknown_format_warnings()), so schema validation never checks
# href shape; this offline check catches at least the common malformations.
#
# @keywords internal
validate_href_value <- function(href) {
  if (!is_nonempty_string(href)) {
    return("must have a non-empty 'href' string")
  }
  if (grepl("[[:space:][:cntrl:]]", href)) {
    return(
      "'href' must be a valid IRI-reference (contains whitespace or control characters)"
    )
  }
  return(NULL)
}


#' Validate Links
#'
#' @noRd
validate_links <- function(links) {
  errors <- character()
  for (i in seq_along(links)) {
    link <- links[[i]]
    if (!inherits(link, "stac_link")) {
      errors <- c(errors, paste0("Link[", i, "] must be a stac_link object"))
      next
    }
    if (!is_nonempty_string(link$rel)) {
      errors <- c(
        errors,
        paste0("Link[", i, "] must have a non-empty 'rel' string")
      )
    }
    href_error <- validate_href_value(link$href)
    if (!is.null(href_error)) {
      errors <- c(errors, paste0("Link[", i, "] ", href_error))
    }
    if (!is.null(link$type) && !is.character(link$type)) {
      errors <- c(errors, paste0("Link[", i, "] 'type' must be a string"))
    }
  }
  return(errors)
}


#' Validate Assets
#'
#' @noRd
validate_assets <- function(assets) {
  errors <- character()
  asset_keys <- names(assets)

  invalid_keys <- is.null(asset_keys) ||
    length(asset_keys) != length(assets) ||
    anyNA(asset_keys) ||
    any(!nzchar(asset_keys))
  if (invalid_keys) {
    errors <- c(
      errors,
      "Field 'assets' must have a non-empty key for every asset"
    )
  }

  if (!is.null(asset_keys) && anyDuplicated(asset_keys)) {
    duplicated_keys <- unique(asset_keys[duplicated(asset_keys)])
    errors <- c(
      errors,
      paste0(
        "Field 'assets' must have unique keys; duplicated: ",
        paste(duplicated_keys, collapse = ", ")
      )
    )
  }

  for (i in seq_along(assets)) {
    key <- if (is.null(asset_keys)) NULL else asset_keys[[i]]
    label <- if (is_nonempty_string(key)) encodeString(key, quote = "'") else i
    asset <- assets[[i]]
    errors <- c(
      errors,
      validate_core_bands_field(
        asset_validation_fields(asset),
        paste0("assets[", label, "]")
      )
    )

    key <- if (is.character(label)) label else paste0("[", i, "]")
    if (!is.list(asset) || !inherits(asset, "stac_asset")) {
      errors <- c(
        errors,
        paste0("Asset ", key, " must be a stac_asset object")
      )
      next
    }
    href_error <- validate_href_value(asset$href)
    if (!is.null(href_error)) {
      errors <- c(errors, paste0("Asset ", key, " ", href_error))
    }
    if (!is.null(asset$roles) && !is.character(asset$roles)) {
      errors <- c(
        errors,
        paste0("Asset ", key, " 'roles' must be a character vector")
      )
    }
  }
  return(errors)
}


has_validation_field <- function(x, field) {
  # Test presence, not value: an explicit JSON null is not omission.
  return(is.list(x) && field %in% names(x))
}


asset_validation_fields <- function(asset) {
  # as.list.stac_asset() flattens extra_fields into the JSON object. A plain,
  # parsed asset already has these fields at the top level.
  if (is.list(asset) && inherits(asset, "stac_asset")) {
    return(asset[["extra_fields"]])
  }
  return(asset)
}


any_asset_has_band_field <- function(assets, field) {
  if (!is.list(assets)) {
    return(FALSE)
  }
  # The executable if/then rules in item.json and the EO v1.1.0 schema test key
  # presence, irrespective of the value. An empty array (or even a malformed
  # value) still counts.
  return(any(vapply(
    assets,
    function(asset) {
      return(has_validation_field(asset_validation_fields(asset), field))
    },
    logical(1)
  )))
}


validate_item_asset_templates <- function(templates) {
  if (!is_validation_object(templates)) {
    return("Field 'item_assets' must be an object")
  }

  errors <- character()
  for (i in seq_along(templates)) {
    key <- names(templates)[[i]]
    label <- if (is_nonempty_string(key)) encodeString(key, quote = "'") else i
    path <- paste0("item_assets[", label, "]")
    template <- templates[[i]]
    if (!is_validation_object(template)) {
      errors <- c(errors, paste0(path, " must be an object"))
      next
    }
    if (has_validation_field(template, "href")) {
      errors <- c(
        errors,
        paste0(path, "$href is prohibited in an Item Asset template")
      )
    }
    errors <- c(errors, validate_core_bands_field(template, path))
  }
  return(errors)
}


is_validation_object <- function(x) {
  # The writer preserves list names: list() is [], a named empty list is {}.
  return(is.list(x) && !is.null(names(x)))
}


validate_core_bands_field <- function(fields, path) {
  if (!has_validation_field(fields, "bands")) {
    return(character())
  }

  bands <- fields[["bands"]]
  path <- paste0(path, "$bands")
  # read_stac() may flatten arrays of scalars in Item properties to vectors.
  # They are not bands, but retain their array indices in the error messages.
  # Plain zero-length vectors also serialize to [] (except raw and NULL).
  if (
    !is.list(bands) &&
      is.null(dim(bands)) &&
      length(bands) != 1L &&
      typeof(bands) %in%
        c("logical", "integer", "double", "complex", "character")
  ) {
    bands <- unname(as.list(bands))
  }
  if (!is.list(bands) || !is.null(names(bands))) {
    return(paste0(path, " must be an array of band objects"))
  }

  errors <- character()
  for (i in seq_along(bands)) {
    errors <- c(
      errors,
      validate_core_band(bands[[i]], paste0(path, "[", i, "]"))
    )
  }
  return(errors)
}


is_band_scalar <- function(x) {
  return(length(x) == 1L && is.null(dim(x)) && !inherits(x, "AsIs"))
}


is_band_string <- function(x) {
  return(is.character(x) && is_band_scalar(x) && !is.na(x))
}


is_band_number <- function(x) {
  return(is.numeric(x) && is_band_scalar(x) && is.finite(x))
}


validate_core_band <- function(band, path) {
  if (!is_validation_object(band)) {
    return(paste0(path, " must be a band object"))
  }
  if (length(band) == 0L) {
    # The STAC Band Object prose requires this; bands.json has no minProperties.
    return(paste0(path, " must have at least one property"))
  }

  errors <- character()
  for (field in intersect(c("name", "unit"), names(band))) {
    if (!is_band_string(band[[field]])) {
      errors <- c(errors, paste0(path, "$", field, " must be a string"))
    }
  }

  if (has_validation_field(band, "description")) {
    value <- band[["description"]]
    if (!is_band_string(value) || !nzchar(value)) {
      errors <- c(
        errors,
        paste0(path, "$description must be a non-empty string")
      )
    }
  }

  if (has_validation_field(band, "data_type")) {
    value <- band[["data_type"]]
    data_types <- c(
      "int8",
      "int16",
      "int32",
      "int64",
      "uint8",
      "uint16",
      "uint32",
      "uint64",
      "float16",
      "float32",
      "float64",
      "cint16",
      "cint32",
      "cfloat32",
      "cfloat64",
      "other"
    )
    if (!is_band_string(value) || !value %in% data_types) {
      errors <- c(errors, paste0(path, "$data_type must be a STAC data type"))
    }
  }

  if (has_validation_field(band, "nodata")) {
    value <- band[["nodata"]]
    if (
      !is_band_number(value) &&
        !(is_band_string(value) && value %in% c("nan", "inf", "-inf"))
    ) {
      errors <- c(
        errors,
        paste0(
          path,
          "$nodata must be a finite number or 'nan', 'inf', or '-inf'"
        )
      )
    }
  }

  if (has_validation_field(band, "statistics")) {
    errors <- c(
      errors,
      validate_core_band_statistics(
        band[["statistics"]],
        paste0(path, "$statistics")
      )
    )
  }
  return(errors)
}


validate_core_band_statistics <- function(statistics, path) {
  if (!is_validation_object(statistics) || length(statistics) == 0L) {
    return(paste0(path, " must be an object with at least one property"))
  }

  errors <- character()
  numeric_fields <- c("minimum", "maximum", "mean", "stddev")
  for (field in intersect(numeric_fields, names(statistics))) {
    if (!is_band_number(statistics[[field]])) {
      errors <- c(errors, paste0(path, "$", field, " must be a finite number"))
    }
  }
  if (has_validation_field(statistics, "count")) {
    count <- statistics[["count"]]
    if (!is_band_number(count) || count < 0 || count != trunc(count)) {
      errors <- c(errors, paste0(path, "$count must be a non-negative integer"))
    }
  }
  if (has_validation_field(statistics, "valid_percent")) {
    percent <- statistics[["valid_percent"]]
    if (!is_band_number(percent) || percent < 0 || percent > 100) {
      errors <- c(
        errors,
        paste0(path, "$valid_percent must be a number between 0 and 100")
      )
    }
  }
  return(errors)
}


#' Validate Extent Object
#'
#' Validates the spatial and temporal extent fields of a STAC Collection.
#' Checks for required bbox and interval fields and ensures proper structure.
#'
#' @details
#' The extent object must contain two required fields:
#' \itemize{
#'   \item \code{spatial}: Contains a \code{bbox} field with a list of one or more bounding boxes.
#'     Each bounding box must be a numeric vector of length 4 (2D: c(west, south, east, north))
#'     or 6 (3D: c(west, south, min_elevation, east, north, max_elevation)).
#'   \item \code{temporal}: Contains an \code{interval} field with a time interval.
#'     The time interval must be a vector of 2 elements representing start and end times
#'     (as character or NA for open-ended intervals).
#' }
#'
#' @noRd
validate_extent <- function(extent) {
  errors <- character()

  # Convert classed extent objects to plain lists for validation.
  if (inherits(extent, "Extent")) {
    extent <- as.list(extent)
  }

  if (!is.list(extent)) {
    return("Field 'extent' must be a list object")
  }

  # Check spatial extent
  if (is.null(extent$spatial)) {
    errors <- c(errors, "Field 'extent$spatial' is required")
  } else {
    spatial <- extent$spatial
    if (is.null(spatial$bbox)) {
      errors <- c(errors, "Field 'extent$spatial$bbox' is required")
    } else if (!is.list(spatial$bbox)) {
      errors <- c(errors, "Field 'extent$spatial$bbox' must be a list object")
    } else if (length(spatial$bbox) == 0L) {
      errors <- c(
        errors,
        "Field 'extent$spatial$bbox' must contain at least one bbox"
      )
    } else {
      for (i in seq_along(spatial$bbox)) {
        bbox <- spatial$bbox[[i]]
        errors <- c(
          errors,
          bbox_errors(
            bbox,
            prefix = paste0("extent$spatial$bbox[", i, "]")
          )
        )
      }
    }
  }

  # Check temporal extent — interval is a list of list(start, end) pairs
  if (is.null(extent$temporal)) {
    errors <- c(errors, "Field 'extent$temporal' is required")
  } else {
    temporal <- extent$temporal
    if (is.null(temporal$interval)) {
      errors <- c(errors, "Field 'extent$temporal$interval' is required")
    } else if (!is.list(temporal$interval)) {
      errors <- c(
        errors,
        "Field 'extent$temporal$interval' must be a list of intervals"
      )
    } else {
      for (i in seq_along(temporal$interval)) {
        iv <- temporal$interval[[i]]
        label <- glue::glue("extent$temporal$interval[[{i}]]")
        if (length(iv) != 2) {
          errors <- c(
            errors,
            glue::glue("{label} must have exactly 2 elements (start, end)")
          )
          next
        }
        # Each endpoint is NULL (open-ended) or an RFC 3339 UTC timestamp
        for (j in 1:2) {
          endpoint <- iv[[j]]
          if (is.null(endpoint)) {
            next
          }
          if (!is_stac_datetime(endpoint)) {
            errors <- c(
              errors,
              glue::glue(
                "{label} endpoint {j} ('{endpoint}') is not a valid ",
                "RFC 3339 UTC timestamp ",
                "(expected e.g. '2020-01-01T00:00:00Z')"
              )
            )
          }
        }
        if (
          !is.null(iv[[1]]) &&
            !is.null(iv[[2]]) &&
            is_stac_datetime(iv[[1]]) &&
            is_stac_datetime(iv[[2]]) &&
            parse_stac_datetime(iv[[2]]) < parse_stac_datetime(iv[[1]])
        ) {
          errors <- c(
            errors,
            glue::glue(
              "{label} end ('{iv[[2]]}') must not be before start ('{iv[[1]]}')"
            )
          )
        }
      }
    }
  }

  return(errors)
}


# bbox_errors() in R/checks.R is the single implementation of the bbox rules.

#' Validate Geometry
#'
#' Validates a GeoJSON geometry object against RFC 7946, checking type,
#' coordinate structure, ring closure, and WGS 84 coordinate ranges.
#'
#' @noRd
validate_geometry <- function(geometry) {
  geometry <- stac_to_nested_list(geometry)
  if (!is.list(geometry)) {
    return("Field 'geometry' must be a GeoJSON geometry object")
  }

  if (
    !is.character(geometry$type) ||
      length(geometry$type) != 1L ||
      is.na(geometry$type)
  ) {
    return("Geometry must have a single string 'type' field")
  }

  valid_types <- c(
    "Point",
    "LineString",
    "Polygon",
    "MultiPoint",
    "MultiLineString",
    "MultiPolygon",
    "GeometryCollection"
  )

  if (!geometry$type %in% valid_types) {
    return(glue::glue(
      "Geometry type '{geometry$type}' is not valid. ",
      "Must be one of: {paste(valid_types, collapse = ', ')}"
    ))
  }

  if (geometry$type == "GeometryCollection") {
    return(validate_geometry_collection(geometry))
  }

  if (is.null(geometry$coordinates)) {
    return(glue::glue(
      "Geometry type '{geometry$type}' must have a 'coordinates' field"
    ))
  }

  return(switch(geometry$type,
    Point = validate_point_coords(geometry$coordinates),
    LineString = validate_linestring_coords(geometry$coordinates),
    Polygon = validate_polygon_coords(geometry$coordinates),
    MultiPoint = validate_multipoint_coords(geometry$coordinates),
    MultiLineString = validate_multilinestring_coords(geometry$coordinates),
    MultiPolygon = validate_multipolygon_coords(geometry$coordinates),
    character()
  ))
}


# --- GeoJSON coordinate helpers (RFC 7946) --------------------------------

# A GeoJSON position is either a numeric vector (2–3 elements) or a list of
# numeric scalars of the same length.  Both forms occur in practice: the
# vector form is the natural R idiom; the list form appears after
# jsonlite::fromJSON(..., simplifyVector = FALSE).
#
# Every number must be finite: JSON has no representation for NA/NaN/Inf, so
# such positions serialise to null (or fail to serialise) and are invalid.
is_geojson_position <- function(x) {
  if (is.numeric(x)) {
    return(length(x) %in% 2:3 && all(is.finite(x)))
  }
  if (is.list(x)) {
    return(
      length(x) %in%
        2:3 &&
        all(vapply(
          x,
          function(v) {
            return(is.numeric(v) && length(v) == 1L && is.finite(v))
          },
          logical(1)
        ))
    )
  }
  return(FALSE)
}

# Extract [lon, lat] from a position, normalised to a numeric pair.
position_lon_lat <- function(x) {
  if (is.numeric(x)) {
    return(x[1:2])
  }
  return(c(as.numeric(x[[1]]), as.numeric(x[[2]])))
}

# Positions must be equal within floating-point tolerance (ring-closure check).
positions_equal <- function(a, b) {
  pa <- position_lon_lat(a)
  pb <- position_lon_lat(b)
  return(isTRUE(all.equal(pa, pb, tolerance = 1e-10, check.names = FALSE)))
}

# Validate a single position, including WGS 84 coordinate-range checks.
# Returns a character vector of error strings (empty when valid).
validate_geojson_position <- function(pos, label) {
  if (!is_geojson_position(pos)) {
    return(glue::glue(
      "{label} must be a position (2 or 3 finite numbers [lon, lat[, elev]])"
    ))
  }
  ll <- position_lon_lat(pos)
  errors <- character()
  if (ll[1] < -180 || ll[1] > 180) {
    errors <- c(
      errors,
      glue::glue(
        "{label} longitude {as.character(signif(ll[1], 6L))} is outside [-180, 180]"
      )
    )
  }
  if (ll[2] < -90 || ll[2] > 90) {
    errors <- c(
      errors,
      glue::glue(
        "{label} latitude {as.character(signif(ll[2], 6L))} is outside [-90, 90]"
      )
    )
  }
  return(errors)
}

# A linear ring (Polygon boundary) must:
#   * be a list of at least 4 positions
#   * be closed: first position == last position
validate_linear_ring <- function(ring, label) {
  errors <- character()
  if (!is.list(ring)) {
    return(glue::glue(
      "{label} must be a list of positions, got {class(ring)[1]}"
    ))
  }
  n <- length(ring)
  if (n < 4L) {
    errors <- c(
      errors,
      glue::glue(
        "{label} must have at least 4 positions (got {n}); ",
        "the first and last must be identical"
      )
    )
    # Can't do closure or per-position checks without enough points; return early
    return(errors)
  }
  for (i in seq_len(n)) {
    errors <- c(
      errors,
      validate_geojson_position(ring[[i]], glue::glue("{label} position[{i}]"))
    )
  }
  if (!positions_equal(ring[[1]], ring[[n]])) {
    first <- paste(round(position_lon_lat(ring[[1]]), 6), collapse = ", ")
    last <- paste(round(position_lon_lat(ring[[n]]), 6), collapse = ", ")
    errors <- c(
      errors,
      glue::glue(
        "{label} is not closed: first position [{first}] != ",
        "last position [{last}]"
      )
    )
  }
  return(errors)
}

# Per-type coordinate validators -----------------------------------------

validate_point_coords <- function(coords) {
  return(validate_geojson_position(coords, "Point coordinates"))
}

validate_linestring_coords <- function(coords) {
  errors <- character()
  if (!is.list(coords)) {
    return("LineString coordinates must be a list of positions")
  }
  if (length(coords) < 2L) {
    errors <- c(
      errors,
      glue::glue(
        "LineString must have at least 2 positions, got {length(coords)}"
      )
    )
  }
  for (i in seq_along(coords)) {
    errors <- c(
      errors,
      validate_geojson_position(
        coords[[i]],
        glue::glue("LineString position[{i}]")
      )
    )
  }
  return(errors)
}

validate_polygon_coords <- function(coords) {
  errors <- character()
  if (!is.list(coords)) {
    return("Polygon coordinates must be a list of linear rings")
  }
  if (length(coords) == 0L) {
    return("Polygon must have at least one ring")
  }
  for (i in seq_along(coords)) {
    label <- if (i == 1L) {
      "Polygon outer ring"
    } else {
      glue::glue("Polygon hole[{i - 1L}]")
    }
    errors <- c(errors, validate_linear_ring(coords[[i]], label))
  }
  return(errors)
}

validate_multipoint_coords <- function(coords) {
  errors <- character()
  if (!is.list(coords)) {
    return("MultiPoint coordinates must be a list of positions")
  }
  for (i in seq_along(coords)) {
    errors <- c(
      errors,
      validate_geojson_position(
        coords[[i]],
        glue::glue("MultiPoint position[{i}]")
      )
    )
  }
  return(errors)
}

validate_multilinestring_coords <- function(coords) { # nolint object_length_linter
  errors <- character()
  if (!is.list(coords)) {
    return(
      "MultiLineString coordinates must be a list of line coordinate arrays"
    )
  }
  for (i in seq_along(coords)) {
    errs <- validate_linestring_coords(coords[[i]])
    if (length(errs)) {
      errors <- c(errors, glue::glue("MultiLineString[{i}]: {errs}"))
    }
  }
  return(errors)
}

validate_multipolygon_coords <- function(coords) {
  errors <- character()
  if (!is.list(coords)) {
    return(
      "MultiPolygon coordinates must be a list of polygon coordinate arrays"
    )
  }
  for (i in seq_along(coords)) {
    errs <- validate_polygon_coords(coords[[i]])
    if (length(errs)) {
      errors <- c(errors, glue::glue("MultiPolygon[{i}]: {errs}"))
    }
  }
  return(errors)
}

validate_geometry_collection <- function(geometry) {
  errors <- character()
  if (is.null(geometry$geometries)) {
    return("GeometryCollection must have a 'geometries' field")
  }
  if (!is.list(geometry$geometries)) {
    return("GeometryCollection 'geometries' must be a list")
  }
  for (i in seq_along(geometry$geometries)) {
    errs <- validate_geometry(geometry$geometries[[i]])
    if (length(errs)) {
      errors <- c(errors, glue::glue("geometries[{i}]: {errs}"))
    }
  }
  return(errors)
}


# --- RFC 3339 datetime helpers ---------------------------------------------
#
# is_stac_datetime(), parse_stac_datetime(), as_stac_datetime() and
# posixct_to_rfc3339() live in R/checks.R so constructors and validators
# share one implementation.

#' Validate Item Properties
#'
#' @noRd
validate_item_properties <- function(properties) {
  errors <- character()

  if (!is.list(properties)) {
    return("Field 'properties' must be an object")
  }

  # Datetime rules, mirroring the item schema's anyOf/dependencies:
  #   * the 'datetime' key must be present (it may be NULL)
  #   * either 'datetime' is a non-null timestamp, or both 'start_datetime'
  #     and 'end_datetime' are present alongside a null 'datetime'
  #   * 'start_datetime' and 'end_datetime' must appear together
  datetime_value <- properties$datetime
  start <- properties$start_datetime
  end <- properties$end_datetime

  if (!("datetime" %in% names(properties))) {
    errors <- c(
      errors,
      paste(
        "Field 'properties$datetime' is required (set it to NULL and provide",
        "both 'start_datetime' and 'end_datetime' for a time range)"
      )
    )
  } else if (is.null(datetime_value) && (is.null(start) || is.null(end))) {
    errors <- c(
      errors,
      paste(
        "When 'properties$datetime' is NULL, both 'start_datetime' and",
        "'end_datetime' are required"
      )
    )
  }
  if (!is.null(start) != !is.null(end)) {
    errors <- c(
      errors,
      "'properties$start_datetime' and 'properties$end_datetime' must be provided together"
    )
  }

  # Every datetime-valued field must be a valid RFC 3339 UTC timestamp
  for (key in c(
    "datetime",
    "start_datetime",
    "end_datetime",
    "created",
    "updated"
  )) {
    if (!(key %in% names(properties))) {
      next
    }
    value <- properties[[key]]
    if (is.null(value)) {
      next # a null 'datetime' is allowed when start/end are present
    }
    if (!is_stac_datetime(value)) {
      errors <- c(
        errors,
        glue::glue(
          "Field 'properties${key}' is not a valid RFC 3339 UTC timestamp ",
          "(got '{value}'; expected e.g. '2023-01-01T00:00:00Z')"
        )
      )
    }
  }

  # A range must not end before it starts
  if (
    !is.null(start) &&
      !is.null(end) &&
      is_stac_datetime(start) &&
      is_stac_datetime(end) &&
      parse_stac_datetime(end) < parse_stac_datetime(start)
  ) {
    errors <- c(
      errors,
      glue::glue(
        "'properties$end_datetime' ('{end}') must not be before ",
        "'properties$start_datetime' ('{start}')"
      )
    )
  }

  return(c(errors, validate_core_bands_field(properties, "properties")))
}


# --- bbox vs geometry containment ------------------------------------------

# Collect every position of a geometry as a flat list.  Positions that are
# themselves malformed are skipped here; validate_geometry() reports those.
geometry_positions <- function(geometry) {
  type <- geometry$type
  if (identical(type, "GeometryCollection")) {
    return(unlist(
      lapply(geometry$geometries, geometry_positions),
      recursive = FALSE
    ))
  }
  coords <- geometry$coordinates
  switch(type,
    Point = list(coords),
    LineString = coords,
    MultiPoint = coords,
    Polygon = unlist(coords, recursive = FALSE),
    MultiLineString = unlist(coords, recursive = FALSE),
    MultiPolygon = unlist(unlist(coords, recursive = FALSE), recursive = FALSE),
    list()
  )
}

# Extract the elevation component of a position (NA when absent).
position_elevation <- function(x) {
  if (is.numeric(x)) {
    return(if (length(x) >= 3L) x[3] else NA_real_)
  }
  return(if (length(x) >= 3L) as.numeric(x[[3]]) else NA_real_)
}

# A GeoJSON bbox is the bounding box of the geometry (RFC 7946 section 5), so
# every position must lie inside it.  A bbox with west > east crosses the
# antimeridian and covers [west, 180] U [-180, east].
validate_bbox_covers_geometry <- function(bbox, geometry) {
  positions <- geometry_positions(stac_to_nested_list(geometry))
  if (length(positions) == 0L) {
    return(character())
  }
  west <- bbox[1]
  south <- bbox[2]
  east <- bbox[3]
  north <- bbox[4]
  has_elevation <- length(bbox) == 6L
  for (i in seq_along(positions)) {
    pos <- positions[[i]]
    if (!is_geojson_position(pos)) {
      next
    }
    ll <- position_lon_lat(pos)
    lon_ok <- if (west <= east) {
      ll[1] >= west && ll[1] <= east
    } else {
      ll[1] >= west || ll[1] <= east
    }
    lat_ok <- ll[2] >= south && ll[2] <= north
    elev_ok <- !has_elevation ||
      (is.na(position_elevation(pos)) ||
         (position_elevation(pos) >= bbox[3] &&
            position_elevation(pos) <= bbox[6]))
    if (!lon_ok || !lat_ok || !elev_ok) {
      return(glue::glue(
        "Field 'bbox' does not contain the geometry: position ",
        "[{paste(format(ll, digits = 6), collapse = ', ')}] ",
        "lies outside bbox ",
        "[{paste(format(bbox, digits = 6), collapse = ', ')}]"
      ))
    }
  }
  return(character())
}

#' Validate a STAC Object Against the Official JSON Schema
#'
#' @description
#' Validates a STAC Catalog, Collection, or Item against the official STAC
#' JSON Schemas hosted at `schemas.stacspec.org`, using the
#' [jsonvalidate](https://CRAN.R-project.org/package=jsonvalidate) package.
#' Unlike [validate_stac()], which applies hand-written structural checks,
#' this function performs authoritative validation against the exact schema
#' that defines the specification.
#'
#' When `validate_extensions = TRUE` (the default), each URI listed in the
#' object's `stac_extensions` field is also used as a JSON Schema and
#' validated against in turn, so extension-level fields are checked as well.
#'
#' @param stac_object A STAC object created with [stac_item()],
#'   [stac_collection()], or [stac_catalog()].
#' @param validate_extensions (logical) If `TRUE` (the default), validate the
#'   serialised object against every JSON Schema URI declared in the object's
#'   `stac_extensions` field in addition to the core STAC schema.
#'
#' @details
#' ## Requirements
#' The `jsonvalidate` package must be installed:
#' ```r
#' install.packages("jsonvalidate")
#' ```
#'
#' ## Network Access
#' Schema files are fetched over the network at validation time — both the
#' core STAC schema and any extension schemas. Internet access is required.
#' Validation will fail with an informative error message if a schema URL
#' cannot be reached.
#'
#' ## Schema URLs
#' The core schema URL is derived from the object type and its `stac_version`
#' field, following the pattern:
#' `https://schemas.stacspec.org/v{stac_version}/{type}-spec/json-schema/{type}.json`
#'
#' ## Return Value
#' Returns the same structure as [validate_stac()]:
#' * `valid` — `TRUE` if no schema errors were found.
#' * `errors` — character vector of error messages, one per violation.
#'   Extension errors are prefixed with the extension schema URI.
#' * `warnings` — always an empty character vector (reserved for future use).
#'
#' ## What the schemas do not check
#' JSON Schema cannot express every rule, and the published STAC schemas do
#' not enforce some of them even where they could:
#' * GeoJSON linear-ring closure and WGS 84 coordinate ranges are **not**
#'   enforced by `geojson.org/schema/Geometry.json`, so an unclosed ring or
#'   `longitude: 200` validates against the schema but is invalid —
#'   [validate_stac()] catches these.
#' * The `iri` and `iri-reference` formats used for `href` and
#'   `stac_extensions` are not implemented by ajv, so malformed URLs are not
#'   flagged here — [validate_stac()] performs a basic offline href check.
#'
#' @return A `stac_validation` S3 object with `valid`, `errors`, and `warnings`
#'   properties.
#'
#' @seealso [validate_stac()] for fast, offline structural checks.
#'
#' @references
#' Official STAC JSON Schemas: \url{https://schemas.stacspec.org}
#'
#' @examples
#' item <- stac_item(
#'   id       = "my-item",
#'   geometry = list(type = "Point", coordinates = c(-105, 40)),
#'   bbox     = c(-105, 40, -105, 40),
#'   datetime = "2023-01-01T00:00:00Z"
#' )
#'
#' \dontrun{
#' result <- validate_stac_schema(item)
#' result$valid
#' result$errors
#' }
#'
#' @export
validate_stac_schema <- function(stac_object, validate_extensions = TRUE) {
  if (!requireNamespace("jsonvalidate", quietly = TRUE)) {
    cli::cli_abort(c(
      "Package 'jsonvalidate' is required for schema validation.",
      i = "Install with: install.packages('jsonvalidate')"
    ))
  }
  if (
    !inherits(stac_object, "stac_item") &&
      !inherits(stac_object, "stac_collection") &&
      !inherits(stac_object, "stac_catalog")
  ) {
    return(new_stac_validation(
      errors = "Object must be a stac_catalog, stac_collection, or stac_item"
    ))
  }
  json <- stac_to_json(stac_object)
  stac_version <- stac_object$stac_version %||% "1.1.0"
  # Reject a malformed version up front with a clear message instead of a
  # confusing schema-download failure for a URL that cannot exist
  if (
    !is.character(stac_version) ||
      length(stac_version) != 1L ||
      is.na(stac_version) ||
      !grepl("^[0-9]+\\.[0-9]+\\.[0-9]+(-[0-9A-Za-z.-]+)?$", stac_version)
  ) {
    return(new_stac_validation(
      errors = as.character(glue::glue(
        "Field 'stac_version' is not a valid STAC version string ",
        "(got '{paste(stac_version, collapse = ', ')}'), ",
        "so no published schema can be selected for it"
      ))
    ))
  }
  core_url <- stac_core_schema_url(stac_object, stac_version)
  errors <- run_schema_validation(json, core_url)
  ext_errors <- character()
  if (validate_extensions) {
    ext_uris <- tryCatch(stac_object$stac_extensions, error = function(e) {
      return(NULL)
    })
    for (ext_uri in ext_uris) {
      errs <- run_schema_validation(json, ext_uri)
      if (length(errs) > 0) {
        ext_errors <- c(ext_errors, glue::glue("[{ext_uri}] {errs}"))
      }
    }
  }
  all_errors <- c(errors, ext_errors)
  return(new_stac_validation(errors = all_errors))
}


# Build the official schemas.stacspec.org URL for the given object type and
# stac_version string (e.g. "1.0.0", "1.1.0").
#
# @keywords internal
stac_core_schema_url <- function(stac_object, stac_version) {
  base <- paste0("https://schemas.stacspec.org/v", stac_version)
  return(
    if (inherits(stac_object, "stac_item")) {
      paste0(base, "/item-spec/json-schema/item.json")
    } else if (inherits(stac_object, "stac_collection")) {
      paste0(base, "/collection-spec/json-schema/collection.json")
    } else {
      paste0(base, "/catalog-spec/json-schema/catalog.json")
    }
  )
}


# Validate a JSON string against a single JSON Schema URL via jsonvalidate.
#
# jsonvalidate (ajv/V8) cannot make HTTP requests, so we download the schema
# and all its $ref dependencies to a session-level cache directory, rewriting
# cross-schema refs to their local cache filenames.  The cached file path is
# then passed to json_validate() so that read_schema_filename() can resolve
# the local dependency chain.
#
# Returns a character vector of formatted error messages (empty when valid).
#
# @keywords internal

# Muffle ajv's "unknown format" warnings while letting every other warning
# through.
#
# The STAC schemas annotate URL-bearing fields (`href`, `providers[].url`, and
# the `stac_extensions` entries) with the JSON Schema `iri` and `iri-reference`
# formats.  ajv, which jsonvalidate runs under V8, implements the `uri` family
# but not the internationalised `iri` variants, so it warns once per occurrence
# and skips that assertion.  The warnings are emitted on every call, say nothing
# about the object being validated, and drown out real ones, so they are
# filtered here.
#
# The cost is that those fields are checked for type but not for shape: a
# malformed URL in an `href` will not be caught by schema validation.  Every
# other constraint in the schema is unaffected.
#
# @keywords internal
suppress_unknown_format_warnings <- function(expr) { # nolint object_length_linter
  return(withCallingHandlers(
    expr,
    warning = function(w) {
      return(
        if (grepl("unknown format", conditionMessage(w), fixed = TRUE)) {
          invokeRestart("muffleWarning")
        }
      )
    }
  ))
}

run_schema_validation <- function(json, schema_url) {
  return(tryCatch(
    {
      local_path <- bundle_schema_url(schema_url)

      result <- suppress_unknown_format_warnings(
        jsonvalidate::json_validate(
          json,
          local_path,
          verbose = TRUE,
          greedy = TRUE,
          engine = "ajv"
        )
      )

      if (isTRUE(result)) {
        return(character())
      }

      errs <- attr(result, "errors")
      if (is.null(errs) || nrow(errs) == 0) {
        return("Schema validation failed (no details available)")
      }

      # Column name changed between jsonvalidate versions: dataPath -> instancePath
      path_col <- if ("instancePath" %in% names(errs)) {
        "instancePath"
      } else {
        "dataPath"
      }
      paths <- errs[[path_col]]

      msgs <- ifelse(
        nchar(paths) > 0,
        paste0(paths, ": ", errs$message),
        errs$message
      )
      unique(msgs)
    },
    error = function(e) {
      return(paste0(
        "Could not fetch or parse schema '",
        schema_url,
        "': ",
        conditionMessage(e)
      ))
    }
  ))
}


# Recursively download a JSON Schema URL and all its $ref dependencies into a
# session-level flat cache directory.  Remote $ref entries in each schema are
# rewritten to point to the corresponding cached filename so that
# read_schema_filename() can resolve the full dependency chain locally.
#
# Returns the local file path of the main (entry) schema.
#
# @keywords internal
bundle_schema_url <- function(schema_url) {
  cache_dir <- file.path(tempdir(), "stacbuildr_schema_cache")
  dir.create(cache_dir, showWarnings = FALSE, recursive = TRUE)

  # Per-call visited guard to break reference cycles
  visited <- new.env(hash = TRUE, parent = emptyenv())

  bundle_one <- function(url) {
    local_path <- url_to_cached_schema_path(url, cache_dir)

    # Already cached from a previous call this session
    if (file.exists(local_path)) {
      return(local_path)
    }
    # Cycle guard (shouldn't happen in valid schemas, but be safe)
    if (exists(url, envir = visited)) {
      return(local_path)
    }
    assign(url, TRUE, envir = visited)

    txt <- tryCatch(
      {
        con <- url(url, open = "r")
        on.exit(close(con), add = TRUE)
        paste(readLines(con, warn = FALSE), collapse = "\n")
      },
      error = function(e) {
        return(cli::cli_abort(
          "Failed to download schema '{url}': {conditionMessage(e)}"
        ))
      }
    )

    parsed <- tryCatch(
      jsonlite::fromJSON(txt, simplifyVector = FALSE),
      error = function(e) {
        return(NULL)
      }
    )
    this_base <- sub("[^/]*$", "", url) # trailing-slash base URL directory

    if (!is.null(parsed)) {
      for (ref in find_schema_refs(parsed)) {
        # Fragment-only refs (#/definitions/...) are local — leave them alone
        if (grepl("^#", ref)) {
          next
        }

        # JSON Schema meta-schema URLs (json-schema.org) are self-describing
        # schemas whose own "$ref" property is an object, not a string. They
        # cannot be bundled safely. Replace the ref with {} (accept-anything),
        # which is the semantic equivalent for how STAC uses these refs
        # (e.g. validating that collection summaries are valid JSON schemas).
        if (grepl("^https?://json-schema\\.org/", ref)) {
          txt <- gsub(
            paste0('"\\$ref":\\s*"', gsub("\\.", "\\\\.", ref), '"'),
            '"description": "any-json-schema"',
            txt
          )
          next
        }

        # Separate the path component from any trailing fragment (#...)
        hash_pos <- regexpr("#", ref, fixed = TRUE)
        if (hash_pos > 0) {
          ref_path <- substr(ref, 1, hash_pos - 1L)
          fragment <- substr(ref, hash_pos, nchar(ref))
        } else {
          ref_path <- ref
          fragment <- ""
        }

        if (!nzchar(ref_path)) {
          next
        } # bare fragment — already guarded above

        # Resolve to an absolute URL, collapsing any ../ segments
        if (grepl("^https?://", ref_path)) {
          abs_url <- ref_path
        } else {
          abs_url <- normalize_schema_url(paste0(this_base, ref_path))
        }

        ref_local <- bundle_one(abs_url)

        # Rewrite: cached flat filename + original fragment
        new_ref <- paste0(basename(ref_local), fragment)
        txt <- gsub(
          paste0('"', ref, '"'),
          paste0('"', new_ref, '"'),
          txt,
          fixed = TRUE
        )
      }
    }

    writeLines(txt, local_path)
    return(local_path)
  }

  return(bundle_one(schema_url))
}


# Convert a schema URL to a safe flat filename in cache_dir.
#
# @keywords internal
url_to_cached_schema_path <- function(url, cache_dir) {
  safe <- gsub("^https?://", "", url)
  safe <- gsub("[^A-Za-z0-9._-]", "_", safe)
  return(file.path(cache_dir, safe))
}


# Collapse any ../ or ./ segments in a URL path component so that relative
# $ref values like "../../item-spec/json-schema/item.json" resolve correctly
# when concatenated onto a base URL.
#
# @keywords internal
normalize_schema_url <- function(url) {
  # Split on "/" but preserve the protocol prefix
  proto <- regmatches(url, regexpr("^https?://", url))
  rest <- sub("^https?://", "", url)
  parts <- strsplit(rest, "/", fixed = TRUE)[[1]]

  stack <- character()
  for (p in parts) {
    if (p == "..") {
      if (length(stack) > 0) stack <- stack[-length(stack)]
    } else if (p != ".") {
      stack <- c(stack, p)
    }
  }
  return(paste0(proto, paste(stack, collapse = "/")))
}


# Recursively collect all "$ref" values from a parsed JSON schema list.
# Guards that x[["$ref"]] is a single character string — the draft-07 meta-
# schema uses "$ref" as a property name whose value is an object, and without
# this check those non-URL values would be mistaken for schema references.
#
# @keywords internal
find_schema_refs <- function(x) {
  if (!is.list(x)) {
    return(character())
  }
  refs <- character()
  ref_val <- x[["$ref"]]
  if (is.character(ref_val) && length(ref_val) == 1L) {
    refs <- ref_val
  }
  for (child in x) {
    refs <- c(refs, find_schema_refs(child))
  }
  return(unique(refs))
}


#' Validate Providers
#'
#' @noRd
validate_providers <- function(providers) {
  errors <- character()
  if (!is.list(providers)) {
    return("Field 'providers' must be a list")
  }
  for (i in seq_along(providers)) {
    provider <- providers[[i]]
    if (!inherits(provider, "stac_provider")) {
      errors <- c(
        errors,
        paste0("Provider[", i, "] must be a stac_provider object")
      )
      next
    }
    if (
      length(provider$name) != 1L ||
        is.na(provider$name) ||
        !nzchar(provider$name)
    ) {
      errors <- c(errors, paste0("Provider[", i, "] must have 'name' field"))
    }
    if (!is.null(provider$roles)) {
      valid_roles <- c("producer", "licensor", "processor", "host")
      if (is.character(provider$roles)) {
        invalid <- setdiff(provider$roles, valid_roles)
        if (length(invalid) > 0) {
          errors <- c(
            errors,
            paste0(
              "Provider[",
              i,
              "] has invalid roles: ",
              paste(invalid, collapse = ", ")
            )
          )
        }
      } else {
        errors <- c(
          errors,
          paste0("Provider[", i, "] 'roles' must be an vector of strings")
        )
      }
    }
  }
  return(errors)
}
