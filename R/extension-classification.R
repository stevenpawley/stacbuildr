#' Add Classification Extension to a STAC Item
#'
#' @description
#' Adds the Classification Extension to a STAC Item. The Classification
#' Extension defines how pixel values in a raster asset map to named categories
#' (thematic classes) or to bit-encoded values (bitfields). It supports two
#' mutually exclusive modes:
#'
#' * **Classes** (`classification:classes`): A list of class objects, each
#'   mapping an integer pixel value to a name, description, and optional
#'   display properties. Suitable for thematic maps like land cover or QA flags
#'   represented as discrete values.
#'
#' * **Bitfields** (`classification:bitfields`): A list of bitfield objects,
#'   each describing a group of bits within an integer pixel value. Each
#'   bitfield carries its own list of class objects. Suitable for packed QA /
#'   mask bands where multiple flags are stored in a single integer (e.g.,
#'   Landsat QA_PIXEL).
#'
#' Only one of `classes` or `bitfields` should be provided. If both are
#' supplied the function will error.
#'
#' @param item A STAC Item object created with `stac_item()`.
#' @param classes (list, optional) A list of class objects created with
#'   `classification_class()`, or plain lists in the `classification:classes`
#'   JSON form. Use this for simple thematic classifications where each integer
#'   pixel value maps to a named category.
#' @param bitfields (list, optional) A list of bitfield objects created with
#'   `classification_bitfield()`, or plain lists in the
#'   `classification:bitfields` JSON form. Use this for packed bitmask bands
#'   where multiple classification flags are encoded within a single integer
#'   value.
#' @param asset_key (character, optional) If provided, attaches the
#'   classification metadata to a specific asset rather than to the item-level
#'   properties. The asset must already exist in the item.
#'
#' @details
#' ## Extension Schema URI
#' `https://stac-extensions.github.io/classification/v2.0.0/schema.json`
#'
#' ## Classes vs Bitfields
#' Use `classes` when each pixel value unambiguously identifies one category
#' (e.g., 1 = Water, 2 = Urban, 3 = Forest). Use `bitfields` when pixel values
#' are bitmasks where individual bits or groups of bits carry independent
#' meaning (e.g., Landsat CFMask QA band).
#'
#' ## Placement
#' The classification fields are typically placed on the asset that contains
#' the classified raster (via `asset_key`). They can also be placed on item
#' properties when the classification applies to the whole item or when the
#' extension is used in collection-level item asset definitions.
#'
#' @return The modified STAC Item with Classification extension fields added.
#'
#' @seealso
#' * [classification_class()] for creating class objects
#' * [classification_bitfield()] for creating bitfield objects
#' * [add_raster_extension()] for adding raster metadata
#' * [stac_item()] for creating STAC Items
#'
#' @references
#' Classification Extension Specification:
#' \url{https://github.com/stac-extensions/classification}
#'
#' @examples
#' # Create an item representing a land cover map
#' item <- stac_item(
#'   id = "lc-2023",
#'   geometry = list(
#'     type = "Polygon",
#'     coordinates = list(list(
#'       c(-105.5, 39.5), c(-104.5, 39.5), c(-104.5, 40.5),
#'       c(-105.5, 40.5), c(-105.5, 39.5)
#'     ))
#'   ),
#'   bbox = c(-105.5, 39.5, -104.5, 40.5),
#'   datetime = "2023-01-01T00:00:00Z"
#' )
#'
#' # Define land cover classes
#' classes <- list(
#'   classification_class(value = 1, name = "water", title = "Water", color_hint = "0000FF"),
#'   classification_class(value = 2, name = "urban", title = "Urban", color_hint = "FF0000"),
#'   classification_class(value = 3, name = "forest", title = "Forest", color_hint = "00FF00"),
#'   classification_class(value = 0, name = "nodata", nodata = TRUE)
#' )
#'
#' # Add classification to an asset
#' item <- item |>
#'   add_asset(
#'     key = "landcover",
#'     href = "https://example.com/lc-2023.tif",
#'     type = "image/tiff; application=geotiff",
#'     roles = c("data")
#'   ) |>
#'   add_classification_extension(classes = classes, asset_key = "landcover")
#'
#' # Bitfield example: Landsat-style QA band
#' qa_classes <- list(
#'   classification_class(value = 0, name = "no_fill", title = "No Fill"),
#'   classification_class(value = 1, name = "fill", title = "Fill")
#' )
#'
#' qa_bitfields <- list(
#'   classification_bitfield(
#'     offset = 0,
#'     length = 1,
#'     classes = qa_classes,
#'     name = "fill",
#'     description = "Image or fill data"
#'   )
#' )
#'
#' item <- item |>
#'   add_asset(
#'     key = "qa_pixel",
#'     href = "https://example.com/qa_pixel.tif",
#'     type = "image/tiff; application=geotiff",
#'     roles = c("data")
#'   ) |>
#'   add_classification_extension(bitfields = qa_bitfields, asset_key = "qa_pixel")
#'
#' @export
add_classification_extension <-
  function(item, classes = NULL, bitfields = NULL, asset_key = NULL) {
    # Argument checks
    if (!inherits(item, "stac_item")) {
      cli::cli_abort("'item' must be a stac_item object")
    }
    if (!is.null(classes) && !is.null(bitfields)) {
      cli::cli_abort("Only one of 'classes' or 'bitfields' may be provided, not both")
    }
    if (is.null(classes) && is.null(bitfields)) {
      cli::cli_abort("At least one of 'classes' or 'bitfields' must be provided")
    }
    if (!is.null(classes)) {
      classes <- validate_classification_classes(classes)
    }
    if (!is.null(bitfields)) {
      bitfields <- validate_classification_bitfields(bitfields)
    }

    # Add the STAC extension schema URL from the extension library
    item <- add_stac_extension(item, "classification")

    if (!is.null(asset_key)) {
      # Assign classes to asset
      if (is.null(item$assets[[asset_key]])) {
        cli::cli_abort("Asset '{asset_key}' does not exist in item")
      }
      if (!is.null(classes)) {
        item$assets[[asset_key]]$extra_fields[[
          "classification:classes"
        ]] <- classes
      } else {
        item$assets[[asset_key]]$extra_fields[[
          "classification:bitfields"
        ]] <- bitfields
      }
    } else {
      # Assign classes to item properties
      if (!is.null(classes)) {
        item$properties[["classification:classes"]] <- classes
      } else {
        item$properties[["classification:bitfields"]] <- bitfields
      }
    }

    return(item)
  }


#' Create a Classification Class Object
#'
#' @description
#' Creates a class object for use with the Classification Extension. Each class
#' maps a single integer pixel value to a human- and machine-readable category
#' definition, with optional display hints such as a colour.
#'
#' @param value (integer, required) The pixel value that corresponds to this
#'   class. Must be an integer.
#' @param name (character, optional) Short machine-readable identifier for the
#'   class. Required as of Classification Extension v2.0. Must consist only of
#'   letters, numbers, hyphens (`-`), and underscores (`_`).
#' @param title (character, optional) Human-readable label for use in legends
#'   and user interfaces.
#' @param description (character, optional) Longer description of the class.
#'   CommonMark 0.29 syntax may be used for rich text.
#' @param color_hint (character, optional) A six-character upper-case
#'   hexadecimal RGB colour string (e.g., `"FF0000"` for red) suggested for
#'   rendering this class in a map or legend.
#' @param nodata (logical, optional) If `TRUE`, marks this value as a no-data
#'   value that should be excluded from analysis.
#' @param percentage (numeric, optional) Percentage of pixels in the dataset
#'   that belong to this class (0–100).
#' @param count (integer, optional) Number of pixels that belong to this class.
#'
#' @return A plain named list in the class's JSON form, with `NULL` fields
#'   dropped. Access fields with `$`.
#'
#' @details
#' ## Name Format
#' The `name` field is required in Classification Extension v2.0. It must
#' contain only letters, numbers, hyphens, and underscores. It is used for
#' machine-readable identification, while `title` provides the human-readable
#' label.
#'
#' ## Colour Hints
#' `color_hint` should be exactly six upper-case hexadecimal characters, for
#' example `"0000FF"` (blue), `"008000"` (green), or `"FF0000"` (red). The
#' value is a display suggestion only and does not affect data interpretation.
#'
#' @examples
#' # Minimal class with just a value
#' cls <- classification_class(value = 1)
#'
#' # Full class definition
#' cls <- classification_class(
#'   value = 2,
#'   name = "urban",
#'   title = "Urban / Built-up",
#'   description = "Impervious surfaces including roads, buildings, and parking.",
#'   color_hint = "FF0000",
#'   percentage = 12.4,
#'   count = 24800L
#' )
#'
#' # No-data class
#' nodata_cls <- classification_class(value = 0, name = "nodata", nodata = TRUE)
#'
#' @export
classification_class <-
  function(
    value = cli::cli_abort("'value' is required"),
    name = NULL,
    title = NULL,
    description = NULL,
    color_hint = NULL,
    nodata = NULL,
    percentage = NULL,
    count = NULL
  ) {
    # Argument checks
    rlang::check_number_whole(value, arg = "value")
    value <- as.integer(value)
    rlang::check_number_whole(count, arg = "count", allow_null = TRUE, min = 0)
    if (!is.null(count)) count <- as.integer(count)
    rlang::check_string(name, arg = "name", allow_null = TRUE, allow_empty = FALSE)

    if (!is.null(name) && !grepl("^[A-Za-z0-9_-]+$", name)) {
      cli::cli_abort(
        "{.arg name} must consist only of letters, numbers, hyphens, and underscores."
      )
    }

    rlang::check_string(title, arg = "title", allow_null = TRUE)
    rlang::check_string(description, arg = "description", allow_null = TRUE)
    rlang::check_bool(nodata, arg = "nodata", allow_null = TRUE)
    rlang::check_number_decimal(
      percentage,
      arg = "percentage",
      allow_null = TRUE,
      min = 0,
      max = 100
    )
    rlang::check_string(color_hint, arg = "color_hint", allow_null = TRUE)

    if (!is.null(color_hint) && !grepl("^[0-9A-F]{6}$", color_hint)) {
      cli::cli_abort("{.arg color_hint} must be exactly 6 upper-case hexadecimal characters.")
    }

    class_cls <- compact_nulls(
      list(
        value = value,
        name = name,
        title = title,
        description = description,
        color_hint = color_hint,
        nodata = nodata,
        percentage = percentage,
        count = count
      )
    )
    return(class_cls)
  }


#' Create a Classification Bitfield Object
#'
#' @description
#' Creates a bitfield object for use with the Classification Extension. A
#' bitfield describes a contiguous group of bits within an integer pixel value,
#' mapping the bit-encoded integer to a set of named classes. Bitfields are
#' used when a single raster band packs multiple independent flags or categories
#' into one integer (e.g., Landsat QA_PIXEL, Sentinel-2 SCL masks).
#'
#' @param offset (integer, required) Zero-based bit position of the least
#'   significant bit of this bitfield. For example, `offset = 0` starts at
#'   bit 0 (the least significant bit).
#' @param length (integer, required) Number of bits that this bitfield spans.
#'   A single-bit flag has `length = 1`; a two-bit quality field has
#'   `length = 2` (representing values 0–3).
#' @param classes (list, required) A list of `classification_class()` objects
#'   describing the possible values within this bitfield.
#' @param name (character, optional) Short machine-readable name for the
#'   bitfield (e.g., `"cloud"`, `"shadow"`). Same format rules as
#'   `classification_class()` name.
#' @param description (character, optional) Human-readable description of what
#'   this bitfield encodes.
#' @param roles (character vector, optional) Roles associated with the
#'   bitfield. Uses the same role vocabulary as STAC asset roles.
#'
#' @return A plain named list in the bitfield's JSON form, with `NULL` fields
#'   dropped. Access fields with `$`.
#'
#' @details
#' ## Bit Extraction
#' To extract the value of a bitfield from a pixel value `x`, the operation is:
#'
#' ```
#' mask  <- (2^length - 1)
#' bits  <- bitwAnd(bitwShiftR(x, offset), mask)
#' ```
#'
#' For example, bits 2–3 of a QA band (`offset = 2`, `length = 2`) are
#' extracted as `bitwAnd(bitwShiftR(x, 2), 3L)`.
#'
#' @examples
#' # Single-bit cloud flag (bit 3 of Landsat QA_PIXEL)
#' cloud_classes <- list(
#'   classification_class(value = 0, name = "not_cloud", title = "Not Cloud"),
#'   classification_class(value = 1, name = "cloud", title = "Cloud")
#' )
#'
#' cloud_bit <- classification_bitfield(
#'   offset = 3,
#'   length = 1,
#'   classes = cloud_classes,
#'   name = "cloud",
#'   description = "Cloud mask flag"
#' )
#'
#' # Two-bit cloud confidence field (bits 8–9 of Landsat QA_PIXEL)
#' confidence_classes <- list(
#'   classification_class(value = 0, name = "none", title = "No Confidence"),
#'   classification_class(value = 1, name = "low", title = "Low Confidence"),
#'   classification_class(value = 2, name = "medium", title = "Medium Confidence"),
#'   classification_class(value = 3, name = "high", title = "High Confidence")
#' )
#'
#' confidence_bit <- classification_bitfield(
#'   offset = 8,
#'   length = 2,
#'   classes = confidence_classes,
#'   name = "cloud_confidence",
#'   description = "Cloud confidence level"
#' )
#'
#' @export
classification_bitfield <- function(
  offset = cli::cli_abort("'offset' is required"),
  length = cli::cli_abort("'length' is required"),
  classes = cli::cli_abort("'classes' is required"),
  name = NULL,
  description = NULL,
  roles = NULL
) {
  # Argument checks
  rlang::check_number_whole(offset, arg = "offset", min = 0)
  offset <- as.integer(offset)
  rlang::check_number_whole(length, arg = "length", min = 1)
  length <- as.integer(length)
  classes <- validate_classification_classes(classes, allow_null = FALSE)
  rlang::check_string(name, arg = "name", allow_null = TRUE, allow_empty = FALSE)
  if (!is.null(name) && !grepl("^[A-Za-z0-9_-]+$", name)) {
    cli::cli_abort(
      "{.arg name} must consist only of letters, numbers, hyphens, and underscores."
    )
  }
  rlang::check_string(description, arg = "description", allow_null = TRUE)
  check_character_vector(roles, "roles", allow_null = TRUE)

  # Return the plain JSON form, with NULL fields dropped
  bitfield_cls <- compact_nulls(
    list(
      offset = offset,
      length = length,
      classes = classes,
      name = name,
      description = description,
      roles = if (is.null(roles)) {
        NULL
      } else {
        as_json_array(roles)
      }
    )
  )
  return(bitfield_cls)
}


# Validate `classification:classes` entries against classification_class()
# and return the stored plain-list form. `allow_null = FALSE` is used by
# classification_bitfield(), where classes are required.
#
# @keywords internal
validate_classification_classes <- function(classes, allow_null = TRUE) {
  return(
    validate_extension_objects(
      classes,
      classification_class,
      "classes",
      "classification_class",
      allow_null = allow_null
    )
  )
}

# Validate `classification:bitfields` entries against classification_bitfield()
# and return the stored plain-list form.
#
# @keywords internal
validate_classification_bitfields <- function(bitfields) {
  return(
    validate_extension_objects(
      bitfields,
      classification_bitfield,
      "bitfields",
      "classification_bitfield"
    )
  )
}
