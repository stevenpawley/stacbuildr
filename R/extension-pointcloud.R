#' Add the Point Cloud Extension to a STAC Item
#'
#' @description
#' Adds the Point Cloud Extension to a STAC Item. The extension describes
#' point cloud datasets acquired from either active or passive sensors — most
#' commonly LiDAR, but also radar, sonar, or imagery-derived (coincidence
#' matched) point clouds — recording how many points the dataset holds, the
#' dimensions (channels) each point carries, and per-channel statistics.
#'
#' @param item A STAC Item object created with `stac_item()`.
#' @param count (integer) **Required.** The number of points in the Item. Must
#'   be a whole number greater than or equal to 0. Values beyond
#'   `.Machine$integer.max` may be passed as a double.
#' @param type (character) **Required.** The phenomenology type of the point
#'   cloud. The specification does not constrain this to a fixed list, but
#'   suggests `"lidar"`, `"eopc"`, `"radar"`, `"sonar"`, and `"other"`; any
#'   other value is accepted with a warning.
#' @param schemas (list, optional) A list of Schema objects created with
#'   [pc_schema()], or plain lists in the `pc:schemas` JSON form, defining the
#'   dimensions/channels of the point cloud in order.
#' @param density (numeric, optional) The number of points per square unit
#'   area, in the units of the data's own coordinate reference system. Must be
#'   greater than or equal to 0.
#' @param statistics (list, optional) A list of Stats objects created with
#'   [pc_statistic()], or plain lists in the `pc:statistics` JSON form, giving
#'   per-channel statistics.
#' @param asset_key (character, optional) If provided, adds the point cloud
#'   fields to a specific asset rather than to the item properties. Useful when
#'   an item bundles several point cloud files that differ in point count,
#'   density, or dimensions.
#'
#' @details
#' ## Extension Schema URI
#' The Point Cloud Extension v2.0.0 schema URI is:
#' `https://stac-extensions.github.io/pointcloud/v2.0.0/schema.json`
#'
#' ## Field Placement
#' All five fields may be placed either on item properties (the default) or on
#' a specific asset via `asset_key`. Asset-level fields were introduced in
#' v2.0.0 of the extension.
#'
#' ## The `type` Field
#' Unlike most enumerated STAC fields, `pc:type` is typed in the JSON Schema as
#' a free-form non-empty string. The values listed in the specification are
#' suggestions rather than a closed set, so an unrecognised value produces a
#' warning rather than an error and is written through unchanged.
#'
#' ## Whole-byte Dimensions
#' `pc:schemas` sizes are in whole bytes. Several LAS point record fields
#' (`ReturnNumber`, `NumberOfReturns`, `ScanDirectionFlag`, and the
#' classification flags) are bit-packed into shared bytes in the file itself
#' and cannot be described that way. The convention established by PDAL, and
#' followed by [item_from_lidr()], is to report each as the unpacked, whole-byte
#' dimension a reader materialises it into.
#'
#' @return The modified STAC Item with Point Cloud extension fields added.
#'
#' @seealso
#' * [pc_schema()] for creating Schema objects
#' * [pc_statistic()] for creating Stats objects
#' * [item_from_lidr()] for building an item straight from a LAS/LAZ file
#'
#' @references
#' Point Cloud Extension Specification:
#' \url{https://github.com/stac-extensions/pointcloud}
#'
#' @examples
#' item <- stac_item(
#'   id = "autzen",
#'   geometry = list(
#'     type = "Polygon",
#'     coordinates = list(list(
#'       c(-123.1, 44.0), c(-123.0, 44.0), c(-123.0, 44.1),
#'       c(-123.1, 44.1), c(-123.1, 44.0)
#'     ))
#'   ),
#'   bbox = c(-123.1, 44.0, -123.0, 44.1),
#'   datetime = "2023-06-15T00:00:00Z"
#' )
#'
#' item <- item |>
#'   add_pointcloud_extension(
#'     count = 10653336,
#'     type = "lidar",
#'     density = 4.664,
#'     schemas = list(
#'       pc_schema("X", size = 8, type = "floating"),
#'       pc_schema("Y", size = 8, type = "floating"),
#'       pc_schema("Z", size = 8, type = "floating"),
#'       pc_schema("Intensity", size = 2, type = "unsigned")
#'     ),
#'     statistics = list(
#'       pc_statistic("Z", position = 2, minimum = 406.14, maximum = 615.26)
#'     )
#'   )
#'
#' @export
add_pointcloud_extension <- function(
  item,
  count,
  type,
  schemas = NULL,
  density = NULL,
  statistics = NULL,
  asset_key = NULL
) {

  if (!inherits(item, "stac_item")) {
    cli::cli_abort("'item' must be a stac_item object")
  }

  if (missing(count)) {
    cli::cli_abort("'count' is required by the Point Cloud extension")
  }

  if (missing(type)) {
    cli::cli_abort("'type' is required by the Point Cloud extension")
  }

  count <- validate_pc_count(count)
  type <- validate_pc_type(type)

  if (!is.null(density)) {
    if (!is.numeric(density) || length(density) != 1 || is.na(density)) {
      cli::cli_abort("'density' must be a single number")
    }
    if (density < 0) {
      cli::cli_abort("'density' must be greater than or equal to 0")
    }
  }

  if (!is.null(schemas)) {
    schemas <- validate_pc_schemas(schemas)
  }

  if (!is.null(statistics)) {
    statistics <- validate_pc_statistics(statistics)
  }

  item <- add_stac_extension(item, "pointcloud")
  fields <- list()
  fields$`pc:count` <- count
  fields$`pc:type` <- type

  if (!is.null(schemas)) {
    fields$`pc:schemas` <- unname(schemas)
  }

  if (!is.null(density)) {
    fields$`pc:density` <- density
  }

  if (!is.null(statistics)) {
    fields$`pc:statistics` <- unname(statistics)
  }

  if (!is.null(asset_key)) {
    if (is.null(item$assets[[asset_key]])) {
      cli::cli_abort("Asset '{asset_key}' does not exist in item")
    }
    for (field_name in names(fields)) {
      item$assets[[asset_key]]$extra_fields[[field_name]] <- fields[[
        field_name
      ]]
    }
  } else {
    for (field_name in names(fields)) {
      item$properties[[field_name]] <- fields[[field_name]]
    }
  }

  return(item)
}


# Point counts are typed "integer" in the schema, so a double is only accepted
# when it holds a whole number. LAS 1.4 allows more points than an R integer
# can hold, and jsonlite writes a whole double without a decimal point, so the
# double is passed through rather than coerced.
coerce_pc_count <- function(count, arg = "count") {
  if (!is.numeric(count) || length(count) != 1 || is.na(count)) {
    cli::cli_abort("'{arg}' must be a single number")
  }

  if (count != trunc(count)) {
    cli::cli_abort("'{arg}' must be a whole number, not {count}")
  }

  if (is.integer(count) || count <= .Machine$integer.max) {
    return(as.integer(count))
  }
  return(count)
}

validate_pc_count <- function(count, arg = "count") {
  count <- coerce_pc_count(count, arg)
  if (count < 0) {
    cli::cli_abort("'{arg}' must be greater than or equal to 0")
  }
  return(count)
}


# pc:type is a free-form non-empty string in the schema; the specification only
# suggests values, so an unknown one warns instead of aborting.
validate_pc_type <- function(type) {
  if (!is.character(type) || length(type) != 1 || is.na(type)) {
    cli::cli_abort("'type' must be a single character string")
  }

  if (!nzchar(type)) {
    cli::cli_abort("'type' must not be an empty string")
  }

  suggested <- c("lidar", "eopc", "radar", "sonar", "other")

  if (!type %in% suggested) {
    cli::cli_warn(c(
      "'type' is {.val {type}}, which is not one of the suggested values.",
      "i" = "The specification suggests {.val {suggested}}, but does not
             restrict {.field pc:type} to them, so this value is kept."
    ))
  }

  return(type)
}


#' Create a Point Cloud Schema Object
#'
#' @description
#' Creates a Schema object for the `pc:schemas` field of the Point Cloud
#' Extension. Each object describes one dimension (channel) of the point cloud:
#' its name, its size in whole bytes, and how its bytes are interpreted.
#'
#' @param name (character) **Required.** The name of the dimension, e.g.
#'   `"X"`, `"Intensity"`, or `"Classification"`.
#' @param size (integer) **Required.** The size of the dimension in whole
#'   bytes. Must be a whole number greater than 0.
#' @param type (character) **Required.** The dimension type. One of
#'   `"floating"`, `"unsigned"`, or `"signed"`.
#'
#' @details
#' Only whole-byte sizes are representable. Bit-packed LAS fields such as
#' `ReturnNumber` are conventionally reported as the unpacked one-byte
#' dimension a reader materialises, which is what [item_from_lidr()] does.
#'
#' @return A plain named list in the schema's JSON form. Access fields with `$`.
#'
#' @seealso [add_pointcloud_extension()], [pc_statistic()]
#'
#' @examples
#' pc_schema("X", size = 8, type = "floating")
#' pc_schema("Intensity", size = 2, type = "unsigned")
#'
#' @export
pc_schema <- function(
  name = cli::cli_abort("'name' is required"),
  size = cli::cli_abort("'size' is required"),
  type = cli::cli_abort("'type' is required")
) {
  rlang::check_string(name, arg = "name", allow_empty = FALSE)
  if (
    !is.numeric(size) ||
      length(size) != 1L ||
      is.na(size) ||
      size != trunc(size)
  ) {
    cli::cli_abort("'size' must be a whole number of bytes")
  }
  size <- as.integer(size)
  if (size <= 0L) {
    cli::cli_abort("size must be greater than 0")
  }
  if (
    !is.character(type) ||
      length(type) != 1L ||
      is.na(type) ||
      !type %in% c("floating", "unsigned", "signed")
  ) {
    cli::cli_abort("type must be floating, unsigned, or signed")
  }

  return(list(name = name, size = size, type = type))
}


#' Create a Point Cloud Statistics Object
#'
#' @description
#' Creates a Stats object for the `pc:statistics` field of the Point Cloud
#' Extension, giving statistics for one dimension (channel) of the point cloud.
#'
#' @param name (character) **Required.** The name of the channel, matching the
#'   corresponding [pc_schema()] `name`.
#' @param position (integer, optional) The zero-based position of the channel
#'   within `pc:schemas`.
#' @param average (numeric, optional) The average of the channel.
#' @param count (integer, optional) The number of elements in the channel.
#' @param maximum (numeric, optional) The maximum value of the channel.
#' @param minimum (numeric, optional) The minimum value of the channel.
#' @param stddev (numeric, optional) The standard deviation of the channel.
#' @param variance (numeric, optional) The variance of the channel.
#'
#' @details
#' The specification requires the channel name and at least one statistic, so
#' supplying `name` alone is an error.
#'
#' @return A plain named list in the statistic's JSON form, with `NULL` fields
#'   dropped. Access fields with `$`.
#'
#' @seealso [add_pointcloud_extension()], [pc_schema()]
#'
#' @examples
#' pc_statistic("Z", position = 2, minimum = 406.14, maximum = 615.26)
#'
#' @export
pc_statistic <- function(
  name = cli::cli_abort("'name' is required"),
  position = NULL,
  average = NULL,
  count = NULL,
  maximum = NULL,
  minimum = NULL,
  stddev = NULL,
  variance = NULL
) {
  rlang::check_string(name, arg = "name", allow_empty = FALSE)
  if (!is.null(position)) {
    if (
      !is.numeric(position) ||
        length(position) != 1L ||
        is.na(position) ||
        position != trunc(position) ||
        position < 0
    ) {
      cli::cli_abort(
        "'position' must be a whole number greater than or equal to 0"
      )
    }
    position <- as.integer(position)
  }
  if (!is.null(count)) {
    count <- validate_pc_count(count)
  }
  rlang::check_number_decimal(average, arg = "average", allow_null = TRUE)
  rlang::check_number_decimal(maximum, arg = "maximum", allow_null = TRUE)
  rlang::check_number_decimal(minimum, arg = "minimum", allow_null = TRUE)
  rlang::check_number_decimal(stddev, arg = "stddev", allow_null = TRUE)
  rlang::check_number_decimal(variance, arg = "variance", allow_null = TRUE)

  values <- list(average, count, maximum, minimum, stddev, variance)
  if (all(vapply(values, is.null, logical(1)))) {
    cli::cli_abort("at least one statistic must be provided")
  }
  # Return the plain JSON form, with NULL fields dropped
  return(compact_nulls(list(
    name = name,
    position = position,
    average = average,
    count = count,
    maximum = maximum,
    minimum = minimum,
    stddev = stddev,
    variance = variance
  )))
}


# Validate `pc:schemas` entries against pc_schema() and return the stored
# plain-list form.
#
# @keywords internal
validate_pc_schemas <- function(schemas) {
  return(validate_extension_objects(schemas, pc_schema, "schemas", "Schema"))
}

# Validate `pc:statistics` entries against pc_statistic() and return the
# stored plain-list form.
#
# @keywords internal
validate_pc_statistics <- function(statistics) {
  return(validate_extension_objects(
    statistics,
    pc_statistic,
    "statistics",
    "Stats"
  ))
}
