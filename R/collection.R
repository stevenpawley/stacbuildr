#' Create a STAC Collection
#'
#' @description
#' Creates a STAC (SpatioTemporal Asset Catalog) Collection object following the
#' STAC specification version 1.1.0. A Collection extends the Catalog specification
#' with additional metadata that helps enable discovery, including spatial and
#' temporal extents, license information, and summaries of the data.
#'
#' @param id (character, required) Identifier for the Collection. Must be unique
#'   across all collections in the root catalog. Should contain only alphanumeric
#'   characters, hyphens, and underscores.
#' @param description (character, required) Detailed multi-line description to
#'   fully explain the Collection. CommonMark 0.29 syntax may be used for rich
#'   text representation. This should provide comprehensive information about the
#'   collection's contents, purpose, and scope.
#' @param license (character, required) Collection's license(s) as an
#'   [SPDX License expression](https://spdx.org/licenses/), `"various"`, or
#'   `"other"`. SPDX expressions such as `"MIT OR CC-BY-4.0"` are allowed. If
#'   the collection includes data with multiple different licenses, use
#'   `"various"` and add a link for each license. In STAC 1.1.0, both
#'   `"proprietary"` and `"various"` are deprecated in favor of SPDX
#'   expressions, or `"other"` with license links. Examples: `"CC-BY-4.0"`,
#'   `"MIT OR Apache-2.0"`, `"other"`.
#' @param extent (stac_extent or list, required) Spatial and temporal extents that
#'   describe the bounds of all Items contained within this Collection. Can be a
#'   `stac_extent` object or a named list with two elements:
#'   * `spatial`: A list with element `bbox` - a list of one or more bounding boxes.
#'     Each bbox is a numeric vector of 4 or 6 numbers: `c(west, south, east, north)`
#'     for 2D or `c(west, south, min_elev, east, north, max_elev)` for 3D. The
#'     first bbox describes the overall spatial extent.
#'   * `temporal`: A list with element `interval` - a list of one or more time
#'     intervals. Each interval is a character vector of length 2 with ISO 8601
#'     datetime strings: `list("start", "end")`. Use `NULL` for open-ended intervals
#'     (e.g., `list("2020-01-01T00:00:00Z", NULL)` for ongoing data). Note: use
#'     `list()` not `c()` - `c()` drops `NULL`, which would produce an invalid interval.
#'
#'   Use the helper function `stac_extent()` to create this structure easily.
#' @param title (character, optional) A short descriptive one-line title for the
#'   Collection. Recommended for human-readable identification.
#' @param stac_version (character, optional) The STAC version the Collection
#'   implements. Defaults to `"1.1.0"`.
#' @param type (character, optional) Must be set to `"Collection"`. Defaults to
#'   `"Collection"`.
#' @param stac_extensions (character vector, optional) A list of extension
#'   identifiers (URIs) that the Collection implements. Common extensions include
#'   Item Assets, Version, Scientific Citation, and more. Each should be a full
#'   URI to the extension's JSON schema. Default is `NULL`.
#' @param keywords (character vector, optional) List of keywords describing the
#'   Collection. Helps with discovery and categorization.
#' @param providers (list, optional) A list of Provider objects. Each provider
#'   should be a list with fields: `name` (required), `description`, `roles`
#'   (e.g., "producer", "licensor", "processor", "host"), and `url`. Use the
#'   helper function `stac_provider()` to create providers.
#' @param links (list, optional) An array of Link objects. Common link relations
#'   for Collections include `"self"`, `"root"`, `"parent"`, `"item"`, `"child"`,
#'   and `"license"`. Note that while Catalogs require at least one item or child
#'   link, this is not required for Collections (but recommended). Defaults to an
#'   empty list.
#' @param summaries (list, optional) A map of property summaries that describe the
#'   range of values for properties found in the Items of this Collection. Strongly
#'   recommended. Each property can be summarized as an array of unique values, a
#'   range (with `minimum` and `maximum`), or a JSON Schema. Common properties to
#'   summarize include `"datetime"`, `"platform"`, `"instruments"`, `"gsd"`,
#'   `"eo:cloud_cover"`, etc. Use `stac_summaries()` helper to create this.
#' @param assets (list, optional) Dictionary of asset objects that can be downloaded
#'   at the Collection level (not Item-specific assets). This is for assets that
#'   apply to the entire collection, such as preview images or documentation.
#'   For describing what assets are available in Items, use the Item Assets extension.
#' @param conformsTo (character vector, optional) A list of URIs declaring conformance
#'   to STAC API specifications or other standards. Introduced in STAC 1.1.0.
#' @param ... Additional fields to include in the collection. This allows for custom
#'   extensions or additional metadata beyond the core specification.
#'
#' @details
#' ## Required Fields
#' The STAC Collection specification requires these fields:
#' * `type`: Must be "Collection"
#' * `stac_version`: STAC specification version (currently "1.1.0")
#' * `id`: Unique identifier for the collection
#' * `description`: Detailed description of the collection
#' * `license`: License identifier
#' * `extent`: Spatial and temporal extents (both required)
#' * `links`: Array of link objects (can be empty)
#'
#' ## Recommended Fields
#' * `title`: Short, human-readable title
#' * `keywords`: Keywords for discovery
#' * `providers`: Information about data providers
#' * `summaries`: Summaries of Item properties
#'
#' ## Extent Structure
#' The extent object must contain both `spatial` and `temporal` extents:
#'
#' ```r
#' extent = list(
#'   spatial = list(
#'     bbox = list(
#'       c(-180, -90, 180, 90)  # Overall spatial extent
#'     )
#'   ),
#'   temporal = list(
#'     interval = list(
#'       c("2020-01-01T00:00:00Z", "2020-12-31T23:59:59Z")
#'     )
#'   )
#' )
#' ```
#'
#' ## License Values in STAC 1.1.0
#' The license field was updated in STAC 1.1.0:
#' * Use SPDX expressions when possible (e.g., "CC-BY-4.0", "MIT OR Apache-2.0")
#' * Use `"other"` for custom/proprietary licenses (replaces deprecated "proprietary")
#' * `"various"` and `"proprietary"` are deprecated in STAC 1.1.0; SPDX
#'   expressions (e.g. "CC-BY-4.0 OR MIT") can express multiple licenses
#' * When using `"other"`, `"various"`, or multiple sources, add license
#'   link(s) in the links array
#'
#' ## Summaries
#' Summaries help users understand the range of values in the collection without
#' inspecting all Items. Three formats are supported:
#' * Array of unique values: `list(platform = c("landsat-8", "landsat-9"))`
#' * Range with min/max: `list(gsd = list(minimum = 15, maximum = 30))`
#' * JSON Schema: For complex validation rules
#'
#' @return An S3 object of class `stac_collection` (extending `stac_catalog`)
#'   containing the collection metadata. Convert to a plain list for JSON
#'   serialization with `as.list()`, or write directly to disk using `write_stac()`.
#'
#' @seealso
#' * [stac_catalog()] for creating STAC Catalogs
#' * [stac_item()] for creating STAC Items
#' * [stac_extent()] for creating extent objects
#' * [stac_provider()] for creating provider objects
#' * [stac_summaries()] for creating summaries
#' * [add_link()] for adding links to collections
#'
#' @references
#' STAC Collection Specification:
#' \url{https://github.com/radiantearth/stac-spec/blob/v1.1.0/collection-spec/collection-spec.md}
#'
#' @examples
#' # Basic collection with minimal required fields
#' collection <- stac_collection(
#'   id = "landsat-8-c2-l2",
#'   description = "Landsat 8 Collection 2 Level-2 Surface Reflectance",
#'   license = "CC0-1.0",
#'   extent = list(
#'     spatial = list(bbox = list(c(-180, -90, 180, 90))),
#'     temporal = list(interval = list(list("2013-04-11T00:00:00Z", NULL)))
#'   )
#' )
#'
#' # Collection with all recommended fields
#' collection <- stac_collection(
#'   id = "sentinel-2-l2a",
#'   title = "Sentinel-2 Level-2A",
#'   description = paste(
#'     "Sentinel-2 Level-2A provides Bottom-Of-Atmosphere (BOA) reflectance",
#'     "images derived from the associated Level-1C products."
#'   ),
#'   license = "other",
#'   extent = stac_extent(
#'     spatial_bbox = list(c(-180, -90, 180, 90)),
#'     temporal_interval = list(list("2015-06-27T00:00:00Z", NULL))
#'   ),
#'   keywords = c("sentinel", "esa", "msi", "copernicus", "earth observation"),
#'   providers = list(
#'     stac_provider(
#'       name = "ESA",
#'       roles = c("producer", "licensor"),
#'       url = "https://earth.esa.int/web/guest/home"
#'     )
#'   ),
#'   summaries = list(
#'     platform = c("sentinel-2a", "sentinel-2b"),
#'     instruments = c("msi"),
#'     gsd = c(10, 20, 60),
#'     bands = list(
#'       list(name = "B01", common_name = "coastal"),
#'       list(name = "B02", common_name = "blue"),
#'       list(name = "B03", common_name = "green")
#'     )
#'   )
#' )
#'
#' # Add links
#' collection <- collection |>
#'   add_self_link("https://example.com/collections/sentinel-2-l2a.json") |>
#'   add_root_link("https://example.com/catalog.json") |>
#'   add_link(
#'     rel = "license",
#'     href = "https://sentinel.esa.int/documents/247904/690755/Sentinel_Data_Legal_Notice",
#'     type = "text/html",
#'     title = "Sentinel Data Terms and Conditions"
#'   )
#'
#' # Collection with multiple licenses
#' multi_license_collection <- stac_collection(
#'   id = "mixed-sources",
#'   description = "Collection with data from multiple sources with different licenses",
#'   license = "CC-BY-4.0 OR MIT",
#'   extent = stac_extent(
#'     spatial_bbox = list(c(-120, 30, -110, 40)),
#'     temporal_interval = list(c("2020-01-01T00:00:00Z", "2023-12-31T23:59:59Z"))
#'   )
#' ) |>
#'   add_link("license", "https://creativecommons.org/licenses/by/4.0/",
#'     title = "CC-BY-4.0 for Landsat data"
#'   ) |>
#'   add_link("license", "https://opensource.org/license/mit",
#'     title = "MIT for auxiliary data"
#'   )
#'
#' # Convert to JSON
#' collection_json <- jsonlite::toJSON(as.list(collection), auto_unbox = TRUE, pretty = TRUE)
#' cat(collection_json)
#'
#' @export
stac_collection <- function(
  id,
  description,
  license,
  extent,
  title = NULL,
  stac_version = "1.1.0",
  type = "Collection",
  stac_extensions = NULL,
  keywords = NULL,
  providers = NULL,
  links = list(),
  summaries = NULL,
  assets = NULL,
  conformsTo = NULL, # nolint object_name_linter
  ...
) {
  # Basic argument checks
  # Both "proprietary" and "various" are deprecated in STAC 1.1.0
  if (identical(license, "proprietary")) {
    cli::cli_inform(c(
      "'proprietary' is deprecated as a license identifier in STAC 1.1.0.",
      i = paste(
        "Use 'other' instead, and add a link with rel='license' pointing",
        "to the license document."
      )
    ))
  }

  if (identical(license, "various")) {
    cli::cli_inform(c(
      "'various' is deprecated as a license identifier in STAC 1.1.0.",
      i = paste(
        "Use an SPDX expression (e.g. 'CC-BY-4.0 OR MIT') when the licenses",
        "are known, or 'other' with links with rel='license' for each license."
      )
    ))
  }

  if (!inherits(extent, "Extent")) {
    if (!is.list(extent) || !all(c("spatial", "temporal") %in% names(extent))) {
      cli::cli_abort(
        "'extent' must be an Extent object (from stac_extent()) or a list with 'spatial' and 'temporal' elements"
      )
    }
    extent <- stac_extent(
      spatial_bbox = extent$spatial$bbox,
      temporal_interval = extent$temporal$interval
    )
  }

  # Use catalog to initiate collection (but unclassed)
  object <- c(
    unclass(stac_catalog(
      id = id,
      description = description,
      title = title,
      stac_version = stac_version,
      type = type,
      stac_extensions = stac_extensions,
      conformsTo = conformsTo,
      links = links,
      ...
    )),
    list(
      license = license,
      extent = extent,
      keywords = keywords,
      providers = normalize_providers(providers),
      summaries = if (
        is.null(summaries) || inherits(summaries, "stac_summaries")
      ) {
        summaries
      } else if (is.list(summaries)) {
        do.call(stac_summaries, summaries)
      } else {
        cli::cli_abort(
          "'summaries' must be a stac_summaries object or named list"
        )
      },
      assets = normalize_assets(assets)
    )
  )

  # Validation
  rlang::check_string(object$license, arg = "license", allow_empty = FALSE)
  warn_unsupported_stac_version(object$stac_version)
  check_character_vector(object$keywords, "keywords", allow_null = TRUE)
  if (object$type != "Collection") {
    cli::cli_abort("'type' must be 'Collection'")
  }

  # Assign class
  class(object) <- c("stac_collection", "stac_catalog", "stac_object")
  return(object)
}


#' @exportS3Method
as.list.stac_collection <- function(x, ...) {
  # Initiate list with required fields
  out <- list(
    type = x$type,
    stac_version = x$stac_version,
    id = x$id,
    description = x$description,
    license = x$license,
    extent = x$extent,
    links = x$links
  )

  # Add optional fields
  if (!is.null(x$title)) {
    out$title <- x$title
  }

  if (!is.null(x$keywords) && length(x$keywords) > 0) {
    out$keywords <- as_json_array(x$keywords)
  }

  if (!is.null(x$providers) && length(x$providers) > 0) {
    out$providers <- x$providers
  }

  if (!is.null(x$stac_extensions) && length(x$stac_extensions) > 0) {
    out$stac_extensions <- as.list(x$stac_extensions)
  }

  if (!is.null(x$summaries) && length(unclass(x$summaries)) > 0) {
    out$summaries <- x$summaries
  }

  if (!is.null(x$assets) && length(x$assets) > 0) {
    out$assets <- x$assets
  }

  if (!is.null(x$conformsTo) && length(x$conformsTo) > 0) {
    out$conformsTo <- as_json_array(x$conformsTo)
  }

  if (length(x$extra_fields) > 0) {
    out <- c(out, x$extra_fields)
  }

  return(stac_to_nested_list(out))
}

#' Print a STAC Collection
#'
#' @param x A `stac_collection` object.
#' @param ... Ignored.
#' @param expand Controls the collapsible sections (marked with an arrow).
#'   Use `TRUE` to expand all of them, `FALSE` (the default) to collapse all, or
#'   a character vector of section names to expand only those, e.g.
#'   `c("providers", "summaries")`. Defaults to the `stacbuildr.print.expand`
#'   option.
#' @noRd
#'
#' @exportS3Method
print.stac_collection <- function(x, ..., expand = NULL) {
  cat(
    cli::style_bold(cli::col_cyan(glue::glue("<STAC {x$type}>"))),
    "\n",
    sep = ""
  )
  stac_print_field("id", x$id, function(x) cli::style_bold(cli::col_green(x)))

  if (!is.null(x$title)) {
    stac_print_field("title", x$title)
  }

  stac_print_field("stac_version", x$stac_version, cli::col_silver)
  stac_print_field("description", stac_truncate(x$description))
  stac_print_field("license", x$license, cli::col_magenta)

  # Spatial extent - show first bbox
  bbox <- x$extent$spatial$bbox[[1]]
  stac_print_field(
    "bbox",
    glue::glue("[{stac_fmt_numbers(bbox[1:4], digits = 4)}]")
  )

  # Temporal extent - show first interval
  interval <- x$extent$temporal$interval[[1]]
  t_start <- if (is.null(interval[[1]])) ".." else interval[[1]]
  t_end <- if (is.null(interval[[2]])) ".." else interval[[2]]
  stac_print_field("datetime", glue::glue("{t_start} / {t_end}"))

  if (!is.null(x$keywords) && length(x$keywords) > 0) {
    stac_print_field(
      "keywords",
      stac_truncate(
        paste(x$keywords, collapse = ", ")
      )
    )
  }

  extensions <- x$stac_extensions %||% character(0)
  providers <- x$providers %||% list()
  summaries <- if (is.null(x$summaries)) list() else unclass(x$summaries)
  assets <- x$assets %||% list()
  children <- attr(x, "stac_children") %||% list()
  items <- attr(x, "stac_items") %||% list()

  collapsed <- c(
    if (length(providers) > 0) {
      stac_print_section(
        "providers",
        length(providers),
        summary = stac_preview(vapply(
          providers,
          function(p) {
            return(p$name)
          },
          character(1)
        )),
        lines = function() {
          return(stac_provider_lines(providers))
        },
        expanded = stac_expanded(expand, "providers")
      )
    },
    if (length(summaries) > 0) {
      stac_print_section(
        "summaries",
        length(summaries),
        summary = stac_preview(names(summaries)),
        lines = function() {
          return(stac_field_lines(summaries))
        },
        expanded = stac_expanded(expand, "summaries")
      )
    },
    if (length(assets) > 0) {
      stac_print_section(
        "assets",
        length(assets),
        summary = stac_preview(names(assets)),
        lines = function() {
          return(stac_asset_lines(assets))
        },
        expanded = stac_expanded(expand, "assets")
      )
    },
    if (length(extensions) > 0) {
      stac_print_section(
        "extensions",
        length(extensions),
        summary = stac_preview(stac_extension_names(extensions)),
        lines = function() {
          return(stac_extension_lines(extensions))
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
          return(l$rel)
        },
        character(1)
      )),
      lines = function() {
        return(stac_link_lines(x$links))
      },
      expanded = stac_expanded(expand, "links")
    ),
    if (length(children) > 0) {
      stac_print_section(
        "children",
        length(children),
        summary = stac_preview(names(children)),
        lines = function() {
          return(stac_child_lines(children))
        },
        expanded = stac_expanded(expand, "children")
      )
    },
    if (length(items) > 0) {
      stac_print_section(
        "items",
        length(items),
        summary = stac_preview(vapply(
          items,
          function(i) {
            return(i$id)
          },
          character(1)
        )),
        lines = function() {
          return(stac_item_lines(items))
        },
        expanded = stac_expanded(expand, "items")
      )
    }
  )

  stac_print_hint(sum(collapsed))

  return(invisible(x))
}


#' Create a STAC Extent Object
#'
#' @description
#' Helper function to create a properly formatted extent object for STAC Collections.
#'
#' @param spatial_bbox List of bounding boxes. Each bbox should be a numeric vector
#'   of 4 values `c(west, south, east, north)` or 6 values for 3D
#'   `c(west, south, min_elev, east, north, max_elev)`. The first bbox is the
#'   overall extent.
#' @param temporal_interval List of time intervals. Each interval should be a
#'   list of length 2: `list("start", "end")`. Use `NULL` for open-ended
#'   intervals: `list("start", NULL)`. Times should be RFC 3339 UTC strings
#'   (`"2020-01-01T00:00:00Z"`); `POSIXct`/`POSIXlt`/`Date` values are also
#'   accepted and converted to UTC (`Date` means midnight UTC that day).
#'   Note: use `list()` not `c()` - `c()` drops `NULL`, producing an invalid interval.
#'
#' @return An `Extent` S3 object formatted for STAC Collections, with
#'   `extent$spatial$bbox` and `extent$temporal$interval`.
#'
#' @examples
#' # Simple global extent
#' extent <- stac_extent(
#'   spatial_bbox = list(c(-180, -90, 180, 90)),
#'   temporal_interval = list(list("2020-01-01T00:00:00Z", "2020-12-31T23:59:59Z"))
#' )
#'
#' # Open-ended temporal extent (ongoing collection)
#' extent <- stac_extent(
#'   spatial_bbox = list(c(-120, 30, -110, 40)),
#'   temporal_interval = list(list("2015-01-01T00:00:00Z", NULL))
#' )
#'
#' # Multiple spatial extents (e.g., disjoint regions)
#' extent <- stac_extent(
#'   spatial_bbox = list(
#'     c(-180, -90, 180, 90), # Overall extent
#'     c(-120, 30, -110, 40), # Western US
#'     c(-10, 35, 5, 45) # Western Europe
#'   ),
#'   temporal_interval = list(list("2020-01-01T00:00:00Z", "2023-12-31T23:59:59Z"))
#' )
#'
#' @export
stac_extent <- function(spatial_bbox, temporal_interval) {
  object <- list(
    spatial = list(bbox = spatial_bbox),
    temporal = list(interval = temporal_interval)
  )
  if (!is.list(object[["spatial"]][["bbox"]])) {
    cli::cli_abort("spatial_bbox must be a list of bounding boxes.")
  }
  if (length(object$spatial$bbox) == 0) {
    cli::cli_abort("stac_extent must contain at least one spatial bbox")
  }
  for (i in seq_along(object$spatial$bbox)) {
    errors <- bbox_errors(
      object$spatial$bbox[[i]],
      prefix = glue::glue("Bbox[{i}]")
    )
    if (length(errors) > 0) {
      cli::cli_abort(errors)
    }
  }

  interval <- object[["temporal"]][["interval"]]
  if (!is.list(interval)) {
    cli::cli_abort("temporal_interval must be a list of intervals.")
  }
  if (length(interval) == 0) {
    cli::cli_abort("stac_extent must contain at least one temporal interval")
  }
  for (i in seq_along(interval)) {
    iv <- interval[[i]]
    if (length(iv) != 2) {
      cli::cli_abort(glue::glue(
        "Interval[{i}] must have exactly 2 elements (start, end)"
      ))
    }
    # Accept R date/time objects too; store everything as RFC 3339 UTC strings
    start_val <- as_stac_datetime_or_null(iv[[1]], "interval start")
    end_val <- as_stac_datetime_or_null(iv[[2]], "interval end")
    object$temporal$interval[[i]] <- list(start_val, end_val)
    # compare as instants, not strings, so fractional seconds order correctly
    if (
      !is.null(start_val) &&
        !is.null(end_val) &&
        parse_stac_datetime(end_val) < parse_stac_datetime(start_val)
    ) {
      cli::cli_abort(glue::glue(
        "Interval[{i}]: end ('{end_val}') must be >= start ('{start_val}')"
      ))
    }
  }

  class(object) <- c("Extent", "stac_object")
  return(object)
}


#' Create a STAC Provider Object
#'
#' @description
#' Helper function to create a properly formatted provider object for STAC Collections.
#'
#' @param name (character, required) The name of the organization or individual.
#' @param description (character, optional) Description of the provider.
#' @param roles (character vector, optional) Roles of the provider. Common values:
#'   "producer", "licensor", "processor", "host".
#' @param url (character, optional) Homepage URL for the provider.
#'
#' @return An S3 object representing a STAC Provider. Access its properties
#'   with `$`, for example `provider$name` and `provider$roles`.
#'
#' @examples
#' provider <- stac_provider(
#'   name = "USGS",
#'   description = "United States Geological Survey",
#'   roles = c("producer", "licensor", "host"),
#'   url = "https://www.usgs.gov"
#' )
#' provider$name
#' provider$roles
#'
#' @export
stac_provider <- function(name, description = NULL, roles = NULL, url = NULL) {
  if (is.list(roles)) {
    roles <- unlist(roles, use.names = FALSE)
  }
  object <- list(
    name = name,
    description = description,
    roles = roles,
    url = url
  )
  rlang::check_string(object$name, arg = "name", allow_empty = FALSE)
  rlang::check_string(
    object$description,
    arg = "description",
    allow_null = TRUE
  )
  check_character_vector(object$roles, "roles", allow_null = TRUE)
  invalid <- setdiff(
    object[["roles"]] %||% character(0),
    c("producer", "licensor", "processor", "host")
  )
  if (length(invalid) > 0) {
    cli::cli_abort(glue::glue(
      "roles contains invalid roles: {paste(invalid, collapse = ', ')}"
    ))
  }
  rlang::check_string(object$url, arg = "url", allow_null = TRUE)
  class(object) <- c("stac_provider", "stac_object")
  return(object)
}


#' @exportS3Method
as.list.stac_provider <- function(x, ...) {
  out <- list(name = x$name)
  for (field in c("description", "roles", "url")) {
    value <- x[[field]]
    if (!is.null(value)) {
      out[[field]] <- if (field == "roles") as_json_array(value) else value
    }
  }
  return(out)
}

normalize_providers <- function(x) {
  if (is.null(x)) {
    return(NULL)
  }
  if (!is.list(x)) {
    cli::cli_abort("'providers' must be a list of provider objects.")
  }

  lapply(x, function(provider) {
    if (inherits(provider, "stac_provider")) {
      return(provider)
    }
    if (!is.list(provider) || is.null(provider$name)) {
      cli::cli_abort(c(
        "'provider' must be a stac_provider or a list with a 'name' field.",
        i = "Use stac_provider() to build one."
      ))
    }
    # Roles may arrive as a list after JSON parsing
    if (!is.null(provider$roles)) {
      provider$roles <- unlist(provider$roles, use.names = FALSE)
    }
    do.call(stac_provider, provider)
  })
}


#' Print method for STAC providers
#'
#' @param x A provider object created with [stac_provider()].
#' @param ... Additional arguments (ignored).
#'
#' @return `x`, invisibly.
#'
#' @noRd
#'
#' @exportS3Method
print.stac_provider <- function(x, ...) {
  cat(cli::style_bold(cli::col_cyan("<STAC Provider>")), "\n", sep = "")
  stac_print_field("name", x$name, function(x) {
    cli::style_bold(cli::col_green(x))
  })

  if (!is.null(x$roles)) {
    stac_print_field(
      "roles",
      glue::glue("[{paste(x$roles, collapse = ', ')}]")
    )
  }
  if (!is.null(x$url)) {
    stac_print_field("url", x$url, cli::col_blue)
  }
  if (!is.null(x$description)) {
    stac_print_field("description", x$description)
  }

  return(invisible(x))
}


#' Create STAC Summaries
#'
#' @description
#' Helper function to create property summaries for STAC Collections. Summaries
#' describe the range of values for properties in the collection's Items.
#'
#' @param ... Named arguments where each name is a property and the value is either:
#'   * A vector of unique values
#'   * A list with `minimum` and `maximum` elements
#'   * A nested list for complex properties
#'
#' @return A `stac_summaries` S3 object. Each summary is accessed directly, as
#'   in `summaries$platform`.
#'
#' @examples
#' summaries <- stac_summaries(
#'   platform = c("landsat-8", "landsat-9"),
#'   instruments = c("oli", "tirs"),
#'   gsd = list(minimum = 15, maximum = 30),
#'   bands = list(
#'     list(name = "B1", common_name = "coastal"),
#'     list(name = "B2", common_name = "blue")
#'   )
#' )
#'
#' @export
stac_summaries <- function(...) {
  # Ensure that all objects containing atomic vectors are coerced to lists
  summaries <- lapply(list(...), as_json_array)
  class(summaries) <- c("stac_summaries", "stac_object")
  return(summaries)
}


#' @exportS3Method
as.list.stac_summaries <- function(x, ...) {
  # Strip the class so summaries serialise as a plain JSON object.
  out <- unclass(x)
  attributes(out) <- list(names = names(out))
  return(out)
}

#' Print method for STAC summaries
#'
#' @param x A summaries object created with [stac_summaries()].
#' @param ... Additional arguments (ignored).
#'
#' @return `x`, invisibly.
#'
#' @noRd
#'
#' @exportS3Method
print.stac_summaries <- function(x, ...) {
  cat(cli::style_bold(cli::col_cyan("<STAC Summaries>")), "\n", sep = "")

  fields <- unclass(x)
  attributes(fields) <- list(names = names(fields))
  if (length(fields) == 0) {
    cat(cli::col_silver("  (empty)\n"))
    return(invisible(x))
  }

  width <- max(stac_label_width, nchar(names(fields)))
  for (key in names(fields)) {
    stac_print_field(
      key,
      stac_fmt_value(fields[[key]]),
      width = width
    )
  }

  return(invisible(x))
}

#' Add Item Asset Definitions to a Collection
#'
#' @description
#' Item assets serve two purposes:
#'
#' 1. To provide a human-readable definition of the assets available on the
#' items in a collection.
#' 2. To provide a means to programmatically query what assets are available
#' in a collection without crawling through every item.
#'
#' The `item_assets` field is created by inspecting the items already added
#' to a collection and using the assets present on those items.
#' For each unique asset key, the definition is taken from the first item that
#' contains it (minus the `href` field, which is item-specific).
#'
#' An item asset is almost the same as a regular `stac_asset` object except it
#' doesn't include an `href` field because it is only used to describe assets
#' and does not point to the data itself.
#'
#' @note
#' Item assets are intended to describe the complete set of assets in a
#' collection, so they include every asset key found on any item. Because a
#' single shared definition is derived per key (from the first item that
#' contains it), fields such as `title`, `description`, `type`, and `roles`
#' should ideally be consistent across all items in a collection.
#' Per-asset raster statistics are excluded. If that leaves an empty band,
#' the whole `raster:bands` field is omitted with a warning rather than
#' changing band positions.
#'
#' @param collection A `stac_collection` object with items added via
#'   `add_item()`.
#'
#' @return The collection with `item_assets` populated.
#'
#' @references
#' STAC Collection Specification (`item_assets`):
#' \url{https://github.com/radiantearth/stac-spec/tree/v1.1.0/collection-spec}
#'
#' @seealso
#' * [add_item()] for adding items to a collection
#' * [stac_collection()] for creating collections
#'
#' @examples
#' \dontrun{
#' collection <- stac_collection(
#'   id = "landsat",
#'   description = "Landsat imagery",
#'   license = "other",
#'   extent = stac_extent(
#'     spatial_bbox = list(c(-180, -90, 180, 90)),
#'     temporal_interval = list(list("2020-01-01T00:00:00Z", NULL))
#'   )
#' )
#'
#' item <- stac_item(
#'   id = "LC09_001",
#'   geometry = list(type = "Point", coordinates = c(-120, 48)),
#'   bbox = c(-121, 47, -119, 49),
#'   datetime = "2023-07-01T00:00:00Z"
#' )
#' item <- add_asset(item,
#'   key = "red",
#'   href = "red.tif", type = "image/tiff", roles = "data", title = "Red Band"
#' )
#'
#' collection <- add_item(collection, item)
#' collection <- add_item_assets(collection)
#' }
#'
#' @export
add_item_assets <- function(collection) {
  # Basic checks
  if (!inherits(collection, "stac_collection")) {
    cli::cli_abort("'collection' must be a stac_collection object")
  }

  # Get the objects `stac_items` attribute
  items <- attr(collection, "stac_items")
  if (is.null(items) || length(items) == 0) {
    cli::cli_abort(
      "Collection has no items - add items with add_item() before calling add_item_assets()"
    )
  }

  # Get a list of unique keys across all items, e.g., union of keys for all items
  all_keys <- unique(unlist(lapply(items, function(item) {
    return(names(item$assets))
  })))

  # For each key, take the definition from the first item that contains it
  item_assets <- stats::setNames(vector("list", length(all_keys)), all_keys)
  for (key in all_keys) {
    for (item in items) {
      asset <- item$assets[[key]]
      if (is.null(asset)) {
        next
      }

      item_asset <- list()
      # Copy asset metadata without its item-specific `href`.
      for (field in c("title", "description", "type", "roles")) {
        value <- asset[[field]]
        if (!is.null(value)) {
          item_asset[[field]] <- if (field == "roles") {
            as_json_array(value)
          } else {
            value
          }
        }
      }

      # Reduce S3 extension objects to their JSON-ready shapes before editing.
      item_asset <- c(item_asset, stac_to_nested_list(asset$extra_fields))

      # Statistics are per-asset measurements. If stripping them leaves an
      # empty band, omit the field rather than shift the other band positions.
      if (!is.null(item_asset[["raster:bands"]])) {
        bands <- lapply(item_asset[["raster:bands"]], function(band) {
          return(band[!names(band) %in% "statistics"])
        })
        if (length(bands) > 0L && all(lengths(bands) > 0L)) {
          item_asset[["raster:bands"]] <- bands
        } else {
          cli::cli_warn(c(
            "Omitting {.field raster:bands} from item asset {.val {key}}.",
            i = "Removing per-asset statistics would leave an empty band."
          ))
          item_asset[["raster:bands"]] <- NULL
        }
      }

      for (name in c("eo", "raster")) {
        uri <- item_asset_extension_uri(item, item_asset, key, name)
        if (!is.null(uri)) {
          collection <- declare_stac_extension_uri( # nolint object_usage_linter
            collection,
            name,
            uri
          ) # nolint object_usage_linter
        }
      }
      item_assets[[key]] <- item_asset
      break
    }
  }

  # `item_assets` itself is core in STAC 1.1.0, so it needs no separate URI.
  collection$extra_fields[["item_assets"]] <- Filter(
    Negate(is.null),
    item_assets
  )

  return(collection)
}


item_asset_extension_uri <- function(item, item_asset, key, name) {
  prefix <- paste0(name, ":")
  fields <- names(item_asset) %||% character()
  fields <- fields[startsWith(fields, prefix)]
  in_core_bands <- any(vapply(
    item_asset[["bands"]],
    function(band) {
      return(any(startsWith(names(band) %||% character(), prefix)))
    },
    logical(1)
  ))
  if (!length(fields) && !in_core_bands) {
    return(NULL)
  }

  uris <- unique(
    stac_extension_uris(item$stac_extensions, name) # nolint object_usage_linter
  ) # nolint object_usage_linter
  if (length(uris) > 1L) {
    cli::cli_abort(c(
      "Source item {.val {item$id}} has conflicting {name} declarations: {.val {uris}}.",
      i = "Migrate the {name} fields and their schema declaration together before retrying."
    ))
  }

  # Respect an explicit source version. Only infer v1.1 for its known asset
  # fields; v2 moves band extension fields into the asset or core `bands`.
  v1_uri <- extension_schema_uri(name, stac_extension_entry(name)$version)
  v1_fields <- switch(name,
    eo = c("eo:bands", "eo:cloud_cover", "eo:snow_cover"),
    raster = "raster:bands"
  )
  if (length(uris) && !identical(uris[[1L]], v1_uri)) {
    return(uris[[1L]])
  }
  if (in_core_bands || !all(fields %in% v1_fields)) {
    cli::cli_abort(c(
      "Cannot use the {name} v1.1 schema for asset {.val {key}} on source item {.val {item$id}}.",
      i = "Declare the matching schema on the source item or migrate its {name} metadata to v1.1 before retrying."
    ))
  }
  return(v1_uri)
}
