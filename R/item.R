#' Create a STAC Item
#'
#' @description
#' Creates a STAC (SpatioTemporal Asset Catalog) Item object following the
#' STAC specification version 1.1.0. A STAC Item is a GeoJSON Feature with
#' additional fields that represents an atomic collection of inseparable data
#' and metadata. Items are the core building blocks of STAC catalogs.
#'
#' @param id (character, required) Provider identifier for the Item. The ID
#'   should be unique within the Collection that contains the Item. It's
#'   recommended to use the data provider's existing identification scheme.
#' @param geometry (stac_geometry or list, required) Defines the full
#'   footprint of the asset represented by this Item, formatted according to
#'   RFC 7946, section 3.1 (for geometry) or section 3.2 (if no geometry). Must
#'   be a valid GeoJSON geometry object (e.g., Point, Polygon, MultiPolygon) or
#'   `NULL` for non-spatial items. Coordinates should be in WGS 84 (EPSG:4326)
#'   as (longitude, latitude) or (longitude, latitude, elevation).
#' @param bbox (numeric vector, required if geometry is not NULL) Bounding Box
#'   of the asset represented by this Item, formatted according to RFC 7946,
#'   section 5. Must be a numeric vector of either 4 values `c(west, south,
#'   east, north)` for 2D or 6 values `c(west, south, min_elev, east, north,
#'   max_elev)` for 3D. Required when geometry is not NULL, prohibited when
#'   geometry is NULL.
#' @param datetime (character, POSIXct/POSIXlt, or Date; required unless
#'   start_datetime and end_datetime are provided) The searchable date and time
#'   of the assets, which must be in UTC, formatted according to RFC 3339,
#'   section 5.6: `"2020-01-01T12:00:00Z"`. R date/time objects are converted to
#'   UTC and stored as RFC 3339 strings (`Date` means midnight UTC that day).
#'   Can be `NULL` if `start_datetime` and
#'   `end_datetime` are both provided in properties.
#' @param properties (named list, optional) Additional metadata for the Item.
#'   All properties should be named elements. Common properties include `title`,
#'   `description`, `created`, `updated`, `platform`, `instruments`, `gsd`, etc.
#'   The `datetime` property will be automatically added from the `datetime`
#'   parameter. Default is an empty list.
#' @param assets (named list, optional) Dictionary of asset objects that can be
#'   downloaded or accessed. Each asset should be created with `stac_asset()`.
#'   Keys are asset identifiers (e.g., "visual", "thumbnail"). Default is an
#'   empty list.
#' @param links (list, optional) List of [stac_link()] objects or plain link
#'   lists. Plain lists are converted to S3 link objects.
#'   Items are strongly recommended to provide a link to a STAC Collection.
#'   Use `add_link()` or related helper functions to add links after creation.
#'   Default is an empty list.
#' @param stac_version (character, optional) The STAC version the Item
#'   implements. Defaults to `"1.1.0"`.
#' @param type (character, optional) Type of the GeoJSON Object. MUST be set
#'   to "Feature". Defaults to `"Feature"`.
#' @param stac_extensions (character vector, optional) A list of extension
#'   identifiers (URIs) that the Item implements. Common extensions include EO
#'   (Electro-Optical), SAR, projection, and view extensions. Each should be a
#'   full URI to the extension's JSON schema. Default is `NULL`.
#' @param collection (character, optional) The ID of the STAC Collection this
#'   Item references to with the collection relation type in the links array.
#'   This field is required when a `collection` link is present. Usually set
#'   automatically by `add_item()` when adding to a Collection. Default is
#'   `NULL`.
#' @param start_datetime (character, POSIXct/POSIXlt, or Date, optional) Start
#'   datetime for Items that represent a time range. Only used when `datetime`
#'   is `NULL`.
#' @param end_datetime (character, POSIXct/POSIXlt, or Date, optional) End
#'   datetime for Items that represent a time range. Only used when `datetime`
#'   is `NULL`.
#' @param ... Additional fields to include in the properties object. These will
#'   be merged with the `properties` parameter.
#'
#' @details
#' ## Required Fields
#' Based on the STAC Item specification, Items require:
#' * `type`: Must be "Feature" (auto-set)
#' * `stac_version`: STAC specification version (default "1.1.0")
#' * `id`: Unique identifier within the collection
#' * `geometry`: GeoJSON geometry or NULL
#' * `bbox`: Bounding box (required if geometry is not NULL)
#' * `properties`: Metadata object (must contain `datetime` or
#'   `start_datetime`/`end_datetime`)
#' * `links`: Array of link objects (can be empty)
#' * `assets`: Dictionary of assets (can be empty)
#'
#' ## Properties Object
#' The only required field in properties is `datetime`, but it's recommended
#' to add more fields. Common metadata fields include:
#' * `title`: Short description
#' * `description`: Detailed description
#' * `created`: Creation time
#' * `updated`: Last update time
#' * `platform`: Satellite/platform name
#' * `instruments`: Sensor instruments used
#' * `gsd`: Ground Sample Distance (resolution in meters)
#' * `constellation`: Satellite constellation
#'
#' ## Datetime Handling
#' The datetime property can be `null`, but requires `start_datetime` and
#' `end_datetime` from common metadata to be set. This is useful for Items
#' representing a time range rather than a single point in time.
#'
#' ## Geometry and Bbox
#' * Geometry can be any GeoJSON geometry type (Point, LineString, Polygon,
#'   etc.)
#' * Coordinates must be in WGS 84 (longitude, latitude order)
#' * Bbox enables quick spatial indexing and searching
#' * Both geometry and bbox can be NULL for non-spatial items (rare)
#'
#' ## Collection Relationship
#' Items are strongly recommended to provide a link to a STAC Collection.
#' If Items are part of a STAC Collection, the STAC Collection spec requires
#' Items to link back to the Collection. Use `add_item()` with
#' `add_parent_links = TRUE` to properly establish this relationship.
#'
#' @return An S3 object of class `stac_item` containing the Item metadata
#'   formatted as a GeoJSON Feature. Convert to a plain list for JSON
#'   serialization with `as.list()`, or write directly to disk using
#'   `write_item()`.
#'
#' @seealso
#' * [stac_asset()] for creating asset objects
#' * [add_item()] for adding Items to Collections or Catalogs
#' * [stac_collection()] for creating STAC Collections
#' * [add_link()] for adding links to Items
#'
#' @references
#' STAC Item Specification:
#' \url{https://github.com/radiantearth/stac-spec/blob/v1.1.0/item-spec/item-spec.md} # nolint
#'
#' @examples
#' # Basic Item with point geometry
#' item <- stac_item(
#'   id = "observation-001",
#'   geometry = list(
#'     type = "Point",
#'     coordinates = c(-105.0, 40.0)
#'   ),
#'   bbox = c(-105.0, 40.0, -105.0, 40.0),
#'   datetime = "2023-06-15T10:30:00Z"
#' )
#'
#' # Item with polygon geometry and additional properties
#' item <- stac_item(
#'   id = "LC08_L1TP_044034_20230615",
#'   geometry = list(
#'     type = "Polygon",
#'     coordinates = list(list(
#'       c(-105.5, 39.5),
#'       c(-104.5, 39.5),
#'       c(-104.5, 40.5),
#'       c(-105.5, 40.5),
#'       c(-105.5, 39.5)
#'     ))
#'   ),
#'   bbox = c(-105.5, 39.5, -104.5, 40.5),
#'   datetime = "2023-06-15T17:30:00Z",
#'   properties = list(
#'     title = "Landsat 8 Scene",
#'     platform = "landsat-8",
#'     instruments = c("oli", "tirs"),
#'     gsd = 30,
#'     "eo:cloud_cover" = 5.2
#'   )
#' )
#'
#' # Add assets to the item
#' item <- item |>
#'   add_asset(
#'     key = "visual",
#'     href = "https://example.com/LC08_visual.tif",
#'     title = "True Color Image",
#'     type = "image/tiff; application=geotiff",
#'     roles = c("visual")
#'   ) |>
#'   add_asset(
#'     key = "thumbnail",
#'     href = "https://example.com/LC08_thumb.png",
#'     title = "Thumbnail",
#'     type = "image/png",
#'     roles = c("thumbnail")
#'   )
#'
#' # Item with time range (datetime is NULL)
#' item <- stac_item(
#'   id = "composite-2023-q2",
#'   geometry = list(
#'     type = "Polygon",
#'     coordinates = list(list(
#'       c(-180, -90), c(180, -90), c(180, 90), c(-180, 90), c(-180, -90)
#'     ))
#'   ),
#'   bbox = c(-180, -90, 180, 90),
#'   datetime = NULL,
#'   start_datetime = "2023-04-01T00:00:00Z",
#'   end_datetime = "2023-06-30T23:59:59Z",
#'   properties = list(
#'     title = "Q2 2023 Global Composite"
#'   )
#' )
#'
#' # Item with 3D bbox (including elevation)
#' item <- stac_item(
#'   id = "lidar-001",
#'   geometry = list(
#'     type = "Point",
#'     coordinates = c(-105.0, 40.0, 1500)
#'   ),
#'   bbox = c(-105.0, 40.0, 1500, -105.0, 40.0, 1500),
#'   datetime = "2023-06-15T14:00:00Z"
#' )
#'
#' # Non-spatial item (geometry and bbox are NULL)
#' item <- stac_item(
#'   id = "global-report-2023",
#'   geometry = NULL,
#'   bbox = NULL,
#'   datetime = "2023-12-31T23:59:59Z",
#'   properties = list(
#'     title = "Annual Global Climate Report"
#'   )
#' )
#'
#' # Convert to JSON
#' item_json <- jsonlite::toJSON(
#'   as.list(item),
#'   auto_unbox = TRUE,
#'   pretty = TRUE
#' )
#' cat(item_json)
#'
#' @export
stac_item <- function(
  id,
  geometry,
  bbox = NULL,
  datetime = NULL,
  properties = list(),
  assets = list(),
  links = list(),
  stac_version = "1.1.0",
  type = "Feature",
  stac_extensions = NULL,
  collection = NULL,
  start_datetime = NULL,
  end_datetime = NULL,
  ...
) {
  if (
    !is.null(datetime) && (!is.null(start_datetime) || !is.null(end_datetime))
  ) {
    cli::cli_warn(c(
      "Both 'datetime' and 'start_datetime'/'end_datetime' provided.",
      i = "Using 'start_datetime' and 'end_datetime'."
    ))
    datetime <- NULL
  }

  # Accept R date/time objects as well as RFC 3339 strings; internally
  # everything is stored as an RFC 3339 UTC string
  datetime <- as_stac_datetime(datetime, "datetime")
  start_datetime <- as_stac_datetime(start_datetime, "start_datetime")
  end_datetime <- as_stac_datetime(end_datetime, "end_datetime")

  props <- properties

  if (!is.null(datetime)) {
    props$datetime <- datetime
  } else {
    props["datetime"] <- list(NULL)
    props$start_datetime <- start_datetime
    props$end_datetime <- end_datetime
  }

  extra_props <- list(...)
  if (length(extra_props) > 0) {
    props <- c(props, extra_props)
  }

  props <- normalize_common_arrays(props)
  object <- list(
    type = type,
    stac_version = stac_version,
    id = id,
    geometry = as_stac_geometry(geometry),
    bbox = bbox,
    properties = props,
    links = normalize_links(links),
    assets = normalize_assets(assets),
    stac_extensions = stac_extensions,
    collection = collection
  )

  rlang::check_string(object$type, arg = "type", allow_empty = FALSE)
  rlang::check_string(
    object$stac_version,
    arg = "stac_version",
    allow_empty = FALSE
  )
  warn_unsupported_stac_version(object$stac_version)
  rlang::check_string(object$id, arg = "id", allow_empty = FALSE)

  if (!(is.numeric(object[["bbox"]]) || is.null(object[["bbox"]]))) {
    cli::cli_abort("bbox must be numeric or NULL.")
  }
  if (!is.list(object[["properties"]])) {
    cli::cli_abort("properties must be list.")
  }

  check_character_vector(
    object$stac_extensions,
    "stac_extensions",
    allow_null = TRUE
  )

  rlang::check_string(
    object$collection,
    arg = "collection",
    allow_null = TRUE,
    allow_empty = FALSE
  )
  if (object$type != "Feature") {
    cli::cli_abort("'type' must be 'Feature'")
  }

  if (!is.null(object$geometry) && is.null(object$bbox)) {
    cli::cli_abort("'bbox' is required when 'geometry' is not NULL")
  }

  if (is.null(object$geometry) && !is.null(object$bbox)) {
    cli::cli_abort("'bbox' is prohibited when 'geometry' is NULL")
  }

  bbox_check(object$bbox, "bbox", allow_null = TRUE)

  dt <- object$properties[["datetime"]]
  start_dt <- object$properties[["start_datetime"]]
  end_dt <- object$properties[["end_datetime"]]

  if (is.null(dt) && !((!is.null(start_dt)) && (!is.null(end_dt)))) {
    cli::cli_abort(
      "'properties' must contain 'datetime' or both 'start_datetime' and 'end_datetime'" # nolint
    )
  }

  # as_stac_datetime() above has already validated and canonicalised the
  # strings, so they only need to be compared as instants here
  if (
    !is.null(start_dt) &&
      !is.null(end_dt) &&
      parse_stac_datetime(end_dt) < parse_stac_datetime(start_dt)
  ) {
    cli::cli_abort(glue::glue(
      "'end_datetime' ('{end_dt}') must be >= ",
      "'start_datetime' ('{start_dt}')"
    ))
  }

  class(object) <- c("stac_item", "stac_object")
  object
}

#'
#' @exportS3Method
as.list.stac_item <- function(x, ...) {
  out <- list(
    type = x$type,
    stac_version = x$stac_version,
    id = x$id,
    geometry = x$geometry,
    properties = x$properties,
    links = x$links,
    # Ensure assets serializes as {} not [] when empty
    assets = if (length(x$assets) == 0) {
      setNames(list(), character(0))
    } else {
      x$assets
    }
  )
  if (!is.null(x$bbox)) {
    out$bbox <- x$bbox
  }
  if (!is.null(x$stac_extensions) && length(x$stac_extensions) > 0) {
    out$stac_extensions <- as.list(x$stac_extensions)
  }
  if (!is.null(x$collection)) {
    out$collection <- x$collection
  }
  if (length(x$extra_fields) > 0) {
    out <- c(out, x$extra_fields)
  }
  stac_to_nested_list(out)
}

#' Print a STAC Item
#'
#' @param x A `stac_item` object.
#' @param ... Ignored.
#' @param expand Controls the collapsible sections (marked with an arrow).
#'   Use `TRUE` to expand all of them, `FALSE` (the default) to collapse all, or
#'   a character vector of section names to expand only those, e.g.
#'   `c("assets", "properties")`. Defaults to the `stacbuildr.print.expand`
#'   option.
#' @noRd
#'
#' @exportS3Method
print.stac_item <- function(x, ..., expand = NULL) {
  cat(cli::style_bold(cli::col_cyan("<STAC Item>")), "\n", sep = "")
  stac_print_field("id", x$id, function(x) cli::style_bold(cli::col_green(x)))

  if (!is.null(x$collection)) {
    stac_print_field("collection", x$collection, cli::col_magenta)
  }

  stac_print_field("stac_version", x$stac_version, cli::col_silver)

  # Datetime / time range
  if (!is.null(x$properties[["datetime"]])) {
    stac_print_field("datetime", x$properties[["datetime"]])
  } else if (!is.null(x$properties[["start_datetime"]])) {
    t_start <- x$properties[["start_datetime"]]
    t_end <- x$properties[["end_datetime"]] %||% ".."
    stac_print_field("datetime", glue::glue("{t_start} / {t_end}"))
  }

  # Geometry type and bbox
  if (!is.null(x$geometry)) {
    stac_print_field("geometry", x$geometry$type)
  } else {
    stac_print_field("geometry", "NULL (non-spatial)", cli::col_silver)
  }

  if (!is.null(x$bbox)) {
    stac_print_field(
      "bbox",
      glue::glue("[{stac_fmt_numbers(x$bbox[1:4], digits = 4)}]")
    )
  }

  # Properties other than the datetime fields already shown above
  props <- x$properties[
    !names(x$properties) %in% c("datetime", "start_datetime", "end_datetime")
  ]
  extensions <- x$stac_extensions %||% character(0)

  collapsed <- c(
    if (length(props) > 0) {
      stac_print_section(
        "properties",
        length(props),
        summary = stac_preview(names(props)),
        lines = function() {
          stac_field_lines(props)
        },
        expanded = stac_expanded(expand, "properties")
      )
    },
    stac_print_section(
      "assets",
      length(x$assets),
      summary = stac_preview(names(x$assets)),
      lines = function() {
        stac_asset_lines(x$assets)
      },
      expanded = stac_expanded(expand, "assets")
    ),
    if (length(extensions) > 0) {
      stac_print_section(
        "extensions",
        length(extensions),
        summary = stac_preview(stac_extension_names(extensions)),
        lines = function() {
          stac_extension_lines(extensions)
        },
        expanded = stac_expanded(expand, "extensions")
      )
    },
    stac_print_section(
      "links",
      length(x$links),
      summary = stac_preview(vapply(
        x$links,
        function(l) {
          l$rel
        },
        character(1)
      )),
      lines = function() {
        stac_link_lines(x$links)
      },
      expanded = stac_expanded(expand, "links")
    )
  )

  stac_print_hint(sum(collapsed))
  invisible(x)
}
