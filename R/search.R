# Searching static STAC catalogs ---------------------------------------------
#
# rstac queries STAC *APIs*; a static catalog is only JSON files linked by
# `rel` links, so search here means walking the tree (optionally reading item
# files from disk) and filtering client-side. collect_items() does the walk,
# pruning subtrees whose collection extent cannot match; search_items() applies
# the filters.


#' Search Items in a Static STAC Catalog
#'
#' @description
#' Searches a static STAC Catalog or Collection for Items matching spatial,
#' temporal, and property filters — client-side, without a STAC API. The
#' catalog tree is walked recursively: Items held in memory are used directly,
#' and with `resolve = TRUE` (the default) `item`/`child` links are followed
#' and the JSON documents are read from disk (or over HTTP(S)), pruning any
#' child whose collection `extent` cannot match the `bbox`/`datetime` query.
#'
#' For searching a STAC *API* (Planetary Computer, Earth Search, ...) use the
#' [rstac](https://cran.r-project.org/package=rstac) package instead.
#'
#' @details
#' ## Performance
#' A static catalog has no index, so searching costs one read per catalog,
#' collection, and item document. Subtrees whose collection `extent` cannot
#' match the `bbox`/`datetime` query are pruned before their items are read,
#' and documents at each tree level are fetched in parallel — via the
#' \pkg{mirai} package when installed (cross-platform, including Windows),
#' otherwise via `parallel::mclapply()` on Unix — with up to
#' `getOption("stacbuildr.fetch.cores", 8)` workers (set it to `1` to disable).
#' This is fast for local catalogs and small-to-medium remote ones; for very
#' large remote catalogs, prefer tight `bbox`/`datetime` filters, or convert
#' the items to GeoParquet and query with DuckDB.
#'
#' @param x A `stac_catalog`, `stac_collection`, or `stac_item` object, e.g.
#'   from [stac_catalog()] or [read_stac()].
#' @param bbox (numeric, optional) A length-4 WGS84 bounding box
#'   `c(west, south, east, north)`. Items whose geometry intersects the box are
#'   returned. A box with `west > east` crosses the antimeridian (RFC 7946
#'   section 5.2) and is handled correctly. Mutually exclusive with
#'   `intersects`.
#' @param intersects (list or sf object, optional) A GeoJSON geometry (as a
#'   list, e.g. from `sf::st_geometry()` converted with
#'   `geojsonsf::geojson_sfc()`) or an `sfc`/`sfg` in EPSG:4326. Items whose
#'   geometry intersects it are returned.
#' @param datetime (character, POSIXct/POSIXlt, or Date, optional) An RFC 3339
#'   UTC timestamp (`"2023-06-15T17:30:00Z"`), a range `"start/end"` where either
#'   side may be `".."` for an open end (`"2023-01-01T00:00:00Z/.."`), or an R
#'   date/time object: length 1 for an instant, length 2 `c(start, end)` for a
#'   range with `NA` for an open end. Items whose datetime — or
#'   `start_datetime`/`end_datetime` range — overlaps the query are returned.
#' @param collections (character, optional) Only Items belonging to these
#'   collection ids.
#' @param ids (character, optional) Only Items with these ids.
#' @param extensions (character, optional) Only Items whose `stac_extensions`
#'   declare all of these schema URIs (e.g. the EO extension URI).
#' @param properties (named list, optional) Filters on Item `properties`. A
#'   plain value means equality (`list(platform = "landsat-8")`); a
#'   single-element named list applies an operator:
#'   `list(`eo:cloud_cover` = list("<" = 20))` with operators `"<"`, `"<="`,
#'   `">"`, `">="`, `"=="`, `"!="`, and `"in"` (value must be one of a vector).
#'   Items missing the property never match.
#' @param predicate (function, optional) A function taking one `stac_item` and
#'   returning `TRUE` to keep it. Combined with all other filters (AND).
#' @param limit (integer, optional) Maximum number of Items to return.
#' @param resolve (logical) Follow `item`/`child` links and read the documents
#'   when the objects are not held in memory (as after [read_stac()]). Default
#'   `TRUE`.
#' @param base_path (character) Directory that relative hrefs are resolved
#'   against when reading from disk. Default `"."`.
#' @param ... For `search_items_sf()`, arguments passed to [search_items()].
#'
#' @return `search_items()` returns a `stac_items` object: a named list of
#'   `stac_item` objects (names are Item ids) with a print method. Pass it to
#'   [collection_from_items()] to publish the matches as a subset catalog.
#'   `search_items_sf()` returns the same matches as an `sf` data frame — one
#'   row per Item with `id`, `collection`, the Item properties as columns, and
#'   the footprint as a geometry column in EPSG:4326 — the same shape as
#'   [sf::st_as_sf()] on a catalog.
#'
#' @seealso [collection_from_items()] to publish search results as a STAC
#'   Collection; [sf::st_as_sf()] for all items of a catalog as an `sf` table.
#'
#' @examples
#' collection <- stac_collection(
#'   id = "scenes",
#'   description = "Example scenes",
#'   license = "CC-BY-4.0",
#'   extent = stac_extent(
#'     spatial_bbox = list(c(-115, 50, -113, 52)),
#'     temporal_interval = list(list("2024-01-01T00:00:00Z", NULL))
#'   )
#' )
#' collection <- add_item(collection, stac_item(
#'   id = "scene-1",
#'   geometry = list(type = "Point", coordinates = c(-114, 51)),
#'   bbox = c(-114, 51, -114, 51),
#'   datetime = "2024-06-01T00:00:00Z",
#'   properties = list(`eo:cloud_cover` = 7.5)
#' ))
#' collection <- add_item(collection, stac_item(
#'   id = "scene-2",
#'   geometry = list(
#'     type = "Polygon",
#'     coordinates = list(list(
#'       c(-60, -10), c(-59, -10), c(-59, -9), c(-60, -9), c(-60, -10)
#'     ))
#'   ),
#'   bbox = c(-60, -10, -59, -9),
#'   datetime = "2024-07-15T00:00:00Z",
#'   properties = list(`eo:cloud_cover` = 65)
#' ))
#'
#' # everything in the collection
#' length(search_items(collection))
#'
#' # spatial filter
#' vapply(search_items(collection, bbox = c(-115, 50, -113, 52)),
#'        function(i) i$id, character(1))
#'
#' # temporal filter: an instant, or a range with an open end
#' search_items(collection, datetime = "2024-06-01T00:00:00Z")
#' search_items(collection, datetime = "2024-01-01T00:00:00Z/..")
#'
#' # property filter: cloud cover below 20
#' search_items(collection,
#'              properties = list(`eo:cloud_cover` = list("<" = 20)))
#'
#' # as an sf table
#' search_items_sf(collection, bbox = c(-115, 50, -113, 52))
#'
#' @export
search_items <- function(
  x,
  bbox = NULL,
  intersects = NULL,
  datetime = NULL,
  collections = NULL,
  ids = NULL,
  extensions = NULL,
  properties = NULL,
  predicate = NULL,
  limit = NULL,
  resolve = TRUE,
  base_path = "."
) {
  if (!inherits(x, "stac_catalog") && !inherits(x, "stac_item")) {
    cli::cli_abort(
      "'x' must be a stac_catalog, stac_collection, or stac_item object"
    )
  }
  if (!is.null(bbox) && !is.null(intersects)) {
    cli::cli_abort("Provide only one of 'bbox' and 'intersects'.")
  }

  query_bbox <- if (!is.null(bbox)) check_query_bbox(bbox) else NULL
  query_range <- if (!is.null(datetime)) {
    parse_datetime_query(datetime)
  } else {
    NULL
  }
  query_geom <- if (!is.null(query_bbox)) {
    bbox_query_sfc(query_bbox)
  } else if (!is.null(intersects)) {
    intersects_sfc(intersects)
  } else {
    NULL
  }
  if (!is.null(collections)) {
    check_character_vector(collections, "collections")
  }
  if (!is.null(ids)) {
    check_character_vector(ids, "ids")
  }
  if (!is.null(extensions)) {
    check_character_vector(extensions, "extensions")
  }
  if (!is.null(properties)) {
    if (!is.list(properties) || is.null(names(properties)) ||
      any(!nzchar(names(properties)))) {
      cli::cli_abort("'properties' must be a named list of property filters")
    }
  }
  if (!is.null(predicate) && !is.function(predicate)) {
    cli::cli_abort("'predicate' must be a function taking one stac_item")
  }
  if (!is.null(limit)) {
    if (!is.numeric(limit) || length(limit) != 1L || is.na(limit) ||
      limit < 0) {
      cli::cli_abort("'limit' must be a single non-negative number")
    }
    limit <- as.integer(limit)
  }
  check_flag(resolve, "resolve")
  check_single_character(base_path, "base_path")

  query <- list(
    bbox = query_bbox,
    geom = query_geom,
    range = query_range,
    collections = collections,
    ids = ids,
    extensions = extensions,
    properties = properties,
    predicate = predicate
  )

  walk_and_filter <- function(collections_prune) {
    items <- collect_items(
      x,
      resolve = resolve,
      base_path = base_path,
      collections = collections_prune,
      bbox = query_bbox,
      datetime_range = query_range
    )
    if (length(items) == 0L) {
      return(items)
    }
    keep <- vapply(items, function(item) item_matches(item, query), logical(1))
    return(items[keep])
  }

  result <- walk_and_filter(collections)
  # If a collections filter pruned child collections yet nothing matched, the
  # catalog may link items whose `collection` differs from the containing
  # collection's id (seen in the wild) — retry the walk unpruned; the filter
  # still applies per-Item in item_matches().
  if (length(result) == 0L && !is.null(collections)) {
    result <- walk_and_filter(NULL)
  }
  if (!is.null(limit)) {
    result <- utils::head(result, limit)
  }
  class(result) <- c("stac_items", "list")
  return(result)
}


#' Print method for search results
#'
#' @param x A `stac_items` object, as returned by [search_items()].
#' @param ... Additional arguments (ignored).
#'
#' @return `x`, invisibly.
#'
#' @noRd
#'
#' @exportS3Method
print.stac_items <- function(x, ...) {
  stac_print_header(sprintf("STAC Items (%d)", length(x)))
  if (length(x) == 0L) {
    cat(stac_style_muted("  (empty)\n"))
  } else {
    preview <- utils::head(names(x), 10L)
    line <- paste(preview, collapse = ", ")
    if (length(x) > 10L) {
      line <- paste0(line, stac_style_muted(sprintf(", ... (%d more)", length(x) - 10L)))
    }
    cat(" ", line, "\n", sep = "")
  }
  return(invisible(x))
}


#' Publish Search Results as a STAC Collection
#'
#' @description
#' Wraps a set of Items — typically the result of [search_items()] — in a new
#' STAC Collection whose spatial and temporal extent is derived from the Items
#' with [extent_from_items()], ready to be written to disk with
#' [write_stac()] as a subset catalog:
#'
#' ```r
#' catalog <- read_stac("path/to/catalog.json")
#' subset <- search_items(catalog, bbox = c(-115, 50, -113, 52),
#'                        datetime = "2024-01-01T00:00:00Z/..")
#' collection <- collection_from_items(
#'   subset,
#'   id = "my-subset",
#'   description = "Scenes over the study area in 2024",
#'   license = "CC-BY-4.0"
#' )
#' write_stac(collection, "path/to/subset", catalog_type = "self-contained")
#' ```
#'
#' @details
#' Asset `href`s are carried over from the source Items unchanged. Absolute
#' URLs keep working from the new location; relative hrefs stay relative to
#' the *original* catalog, so either publish the subset next to the original
#' data or rewrite the asset hrefs first.
#'
#' @param items A `stac_item` or a non-empty list of `stac_item` objects, e.g.
#'   the `stac_items` result of [search_items()].
#' @param id (character, required) Collection id.
#' @param description (character, required) Collection description.
#' @param license (character, required) SPDX license id, e.g. `"CC-BY-4.0"`, or
#'   `"various"`/`"proprietary"` where deprecated.
#' @param title (character, optional) Collection title.
#' @param keywords (character, optional) Keywords.
#' @param providers (list, optional) Providers, e.g.
#'   `list(stac_provider("ESA"))`.
#' @param summaries (optional) Collection summaries, e.g. from
#'   [stac_summaries()].
#' @param stac_extensions (character, optional) Extension schema URIs to
#'   declare on the collection.
#' @param stac_version (character) STAC version for the new collection.
#'   Default `"1.1.0"`.
#' @param href (character, optional) Item link hrefs, one per Item; defaults to
#'   `"./<id>/<id>.json"` per Item. See [add_item()].
#'
#' @return A `stac_collection` object containing the Items.
#'
#' @seealso [search_items()] to find the Items; [extent_from_items()] for the
#'   derived extent; [write_stac()] to publish.
#'
#' @export
collection_from_items <- function(
  items,
  id,
  description,
  license,
  title = NULL,
  keywords = NULL,
  providers = NULL,
  summaries = NULL,
  stac_extensions = NULL,
  stac_version = "1.1.0",
  href = NULL
) {
  if (inherits(items, "stac_item")) {
    items <- list(items)
  }
  if (
    !is.list(items) ||
      length(items) == 0L ||
      !all(vapply(items, inherits, logical(1), what = "stac_item"))
  ) {
    cli::cli_abort(
      "'items' must be a stac_item or a non-empty list of stac_item objects (e.g. the result of search_items())"
    )
  }
  check_single_character(id, "id")
  check_single_character(description, "description")
  check_single_character(license, "license")

  extent <- extent_from_items(items)
  collection <- stac_collection(
    id = id,
    description = description,
    license = license,
    extent = extent,
    title = title,
    stac_version = stac_version,
    stac_extensions = stac_extensions,
    keywords = keywords,
    providers = providers,
    summaries = summaries
  )
  for (item in items) {
    collection <- add_item(collection, item, href = href)
  }
  return(collection)
}


#' @rdname search_items
#' @export
search_items_sf <- function(...) {
  items <- search_items(...)
  if (length(items) == 0L) {
    return(sf::st_sf(
      id = character(0),
      collection = character(0),
      geometry = sf::st_sfc(crs = 4326),
      stringsAsFactors = FALSE
    ))
  }
  df <- rows_to_df(lapply(items, item_row))
  geometry <- do.call(c, lapply(items, item_sfc))
  return(sf::st_sf(df, geometry = geometry))
}


# --- query parsing ----------------------------------------------------------

# Validate a query bbox (west, south, east, north).  Like an Item bbox, west >
# east is allowed and means the box crosses the antimeridian; latitude is the
# only ordered pair.
check_query_bbox <- function(bbox) {
  if (!is.numeric(bbox) || length(bbox) != 4L || anyNA(bbox)) {
    cli::cli_abort(
      "'bbox' must be a numeric vector of length 4: c(west, south, east, north)"
    )
  }
  if (bbox[1] < -180 || bbox[1] > 180 || bbox[3] < -180 || bbox[3] > 180) {
    cli::cli_abort("'bbox' longitudes must be in [-180, 180]")
  }
  if (bbox[2] < -90 || bbox[4] > 90) {
    cli::cli_abort("'bbox' latitudes must be in [-90, 90]")
  }
  if (bbox[2] > bbox[4]) {
    cli::cli_abort("'bbox' south must be <= north")
  }
  return(as.numeric(bbox))
}

# Parse the datetime query into a c(start, end) epoch-seconds range.  Accepted
# forms: a single timestamp (zero-width range); a "start/end" string with ".."
# (or empty) open ends, matching STAC API Item Search semantics; or a
# POSIXct/POSIXlt/Date vector of length 1 (instant) or 2 (range, NA = open end).
parse_datetime_query <- function(datetime) {
  # c(NA, NA) (logical) means an open range; treat it as NA POSIXct
  if (is.logical(datetime) && all(is.na(datetime))) {
    datetime <- as.POSIXct(rep(NA_real_, length(datetime)), origin = "1970-01-01", tz = "UTC")
  }
  if (inherits(datetime, c("POSIXct", "POSIXlt", "Date"))) {
    if (length(datetime) > 2L) {
      cli::cli_abort(
        "'datetime' as a date/time vector must have length 1 (instant) or 2 (start, end)"
      )
    }
    strings <- as_stac_datetime(datetime, "datetime")
    to_epoch <- function(s) {
      if (is.na(s)) NA_real_ else parse_stac_datetime(s)
    }
    if (length(strings) == 1L) {
      t <- to_epoch(strings)
      if (is.na(t)) {
        cli::cli_abort("'datetime' must not be NA")
      }
      return(c(t, t))
    }
    start <- to_epoch(strings[1])
    end <- to_epoch(strings[2])
    if (is.na(start) && is.na(end)) {
      cli::cli_abort("'datetime' range must have at least one non-NA end")
    }
    start <- if (is.na(start)) -Inf else start
    end <- if (is.na(end)) Inf else end
    if (end < start) {
      cli::cli_abort("'datetime' range end must not be before its start")
    }
    return(c(start, end))
  }
  check_single_character(datetime, "datetime")
  if (grepl("/", datetime, fixed = TRUE)) {
    parts <- strsplit(datetime, "/", fixed = TRUE)[[1]]
    if (length(parts) != 2L) {
      cli::cli_abort("'datetime' range must have the form \"start/end\"")
    }
    start <- if (parts[1] %in% c("", "..")) {
      -Inf
    } else {
      parse_stac_datetime(parts[1])
    }
    end <- if (parts[2] %in% c("", "..")) {
      Inf
    } else {
      parse_stac_datetime(parts[2])
    }
  } else {
    start <- parse_stac_datetime(datetime)
    end <- start
  }
  if (is.na(start) || is.na(end)) {
    cli::cli_abort(c(
      "'datetime' is not a valid RFC 3339 UTC timestamp or \"start/end\" range.",
      i = "Use e.g. \"2023-06-15T17:30:00Z\" or \"2023-01-01T00:00:00Z/..\"."
    ))
  }
  if (end < start) {
    cli::cli_abort("'datetime' range end must not be before its start")
  }
  return(c(start, end))
}

# An Item's time coverage as c(start, end) epoch seconds.  When both
# start_datetime and end_datetime are present they define the coverage (a
# datetime alongside them is a point inside it); otherwise datetime is a
# zero-width range.  Open ends are +/-Inf.  Unparseable values become NA and
# simply never match.
item_time_range <- function(item) {
  props <- item$properties %||% list()
  start <- props$start_datetime
  end <- props$end_datetime
  if (!is.null(start) && !is.null(end)) {
    return(c(parse_stac_datetime(start), parse_stac_datetime(end)))
  }
  dt <- props$datetime
  if (!is.null(dt)) {
    t <- parse_stac_datetime(dt)
    return(c(t, t))
  }
  s <- if (is.null(start)) -Inf else parse_stac_datetime(start)
  e <- if (is.null(end)) Inf else parse_stac_datetime(end)
  return(c(s, e))
}

# A query geometry as an sfc in EPSG:4326: either an sf/sfc/sfg object or a
# GeoJSON geometry list.
intersects_sfc <- function(geom) {
  if (inherits(geom, "sf")) {
    geom <- sf::st_geometry(geom)
  }
  if (inherits(geom, c("sfc", "sfg"))) {
    out <- if (inherits(geom, "sfc")) geom else sf::st_sfc(geom)
    if (is.na(sf::st_crs(out))) {
      out <- sf::st_set_crs(out, 4326)
    }
    return(out)
  }
  if (is.list(geom)) {
    return(sf::st_set_crs(
      geojsonsf::geojson_sfc(jsonlite::toJSON(
        stac_to_nested_list(geom),
        auto_unbox = TRUE,
        digits = I(15)
      )),
      4326
    ))
  }
  cli::cli_abort(
    "'intersects' must be a GeoJSON geometry list or an sf/sfc/sfg object"
  )
}


# --- bbox helpers (antimeridian-aware) ---------------------------------------

# A bbox as one or two longitude intervals: west > east means the box crosses
# the antimeridian and covers [west, 180] U [-180, east] (RFC 7946 section 5.2).
bbox_lon_intervals <- function(bbox) {
  west <- bbox[1]
  east <- bbox[3]
  if (west <= east) {
    return(list(c(west, east)))
  }
  return(list(c(west, 180), c(-180, east)))
}

# Do two 4-element bboxes overlap in 2D?
bbox_overlaps <- function(a, b) {
  if (!(a[2] <= b[4] && b[2] <= a[4])) {
    return(FALSE)
  }
  for (ia in bbox_lon_intervals(a)) {
    for (ib in bbox_lon_intervals(b)) {
      if (ia[1] <= ib[2] && ib[1] <= ia[2]) {
        return(TRUE)
      }
    }
  }
  return(FALSE)
}

# The query bbox as a (possibly two-part, antimeridian-crossing) polygon sfc.
bbox_query_sfc <- function(bbox) {
  rect <- function(w, s, e, n) {
    sf::st_polygon(list(cbind(
      c(w, e, e, w, w),
      c(s, s, n, n, s)
    )))
  }
  parts <- lapply(bbox_lon_intervals(bbox), function(iv) {
    rect(iv[1], bbox[2], iv[2], bbox[4])
  })
  return(sf::st_sfc(do.call(sf::st_union, parts), crs = 4326))
}


# --- property filter ---------------------------------------------------------

property_ops <- c("<", "<=", ">", ">=", "==", "!=", "in")

# Does an Item property value satisfy a filter spec?  A plain value is an
# equality test; list(op = target) applies a comparison operator.  A missing
# property (NULL) never matches.
match_property <- function(value, spec) {
  if (is.null(value)) {
    return(FALSE)
  }
  if (
    is.list(spec) && length(spec) == 1L && !is.null(names(spec)) &&
      names(spec) %in% property_ops
  ) {
    op <- names(spec)
    target <- spec[[1]]
    ok <- switch(
      op,
      "<" = length(value) == 1L && isTRUE(value < target),
      "<=" = length(value) == 1L && isTRUE(value <= target),
      ">" = length(value) == 1L && isTRUE(value > target),
      ">=" = length(value) == 1L && isTRUE(value >= target),
      "==" = length(value) == 1L &&
        isTRUE(all.equal(value, target, check.attributes = FALSE)),
      "!=" = length(value) == 1L &&
        !isTRUE(all.equal(value, target, check.attributes = FALSE)),
      "in" = any(value %in% target),
      FALSE
    )
    return(isTRUE(ok))
  }
  return(
    length(value) == 1L &&
      isTRUE(all.equal(value, spec, check.attributes = FALSE))
  )
}


# --- catalog walk ------------------------------------------------------------

# Read one document, returning NULL on any error (missing file, bad JSON,
# failed strict construction is handled inside read_stac()).
fetch_stac_one <- function(path) {
  return(tryCatch(read_stac(path), error = function(e) NULL))
}

# Read many documents, in parallel when worthwhile.  The reads are independent
# and I/O-bound, so parallel workers speed up wide trees over HTTP
# dramatically.  Preferred backend is mirai (cross-platform, including
# Windows); falls back to fork-based parallel::mclapply on Unix, then to
# sequential.  Set options(stacbuildr.fetch.cores = 1) to force sequential.
fetch_stac_many <- function(paths) {
  if (length(paths) <= 1L) {
    return(lapply(paths, fetch_stac_one))
  }
  cores <- getOption("stacbuildr.fetch.cores", 8L)
  if (!is.numeric(cores) || length(cores) != 1L || is.na(cores)) {
    cores <- 8L
  }
  cores <- min(as.integer(cores), length(paths))
  if (cores <= 1L) {
    return(lapply(paths, fetch_stac_one))
  }
  if (requireNamespace("mirai", quietly = TRUE)) {
    return(fetch_stac_many_mirai(paths, cores))
  }
  if (
    .Platform$OS.type != "windows" &&
      requireNamespace("parallel", quietly = TRUE)
  ) {
    return(parallel::mclapply(
      paths,
      fetch_stac_one,
      mc.cores = cores,
      mc.preschedule = TRUE
    ))
  }
  return(lapply(paths, fetch_stac_one))
}

# mirai backend: persistent daemons, stacbuildr loaded on each (the dev version
# when running under pkgload::load_all(), else the installed package).
fetch_stac_many_mirai <- function(paths, cores) {
  mirai::daemons(cores)
  dev <- requireNamespace("pkgload", quietly = TRUE) &&
    pkgload::is_dev_package("stacbuildr")
  pkg_dir <- system.file(package = "stacbuildr")
  mirai::everywhere(
    if (dev) {
      pkgload::load_all(pkg_dir, quiet = TRUE)
    } else {
      library(stacbuildr)
    },
    dev = dev,
    pkg_dir = pkg_dir
  )
  results <- mirai::collect_mirai(mirai::mirai_map(paths, fetch_stac_one))
  # a dead daemon yields a miraiError instead of a document — treat as missing
  return(lapply(results, function(r) {
    if (inherits(r, "miraiError")) NULL else r
  }))
}

# Resolve an href against the base of the document that contains it.  Returns
# the path to read and the base to use for that document's own relative hrefs.
resolve_href <- function(href, base_path) {
  if (grepl("^https?://", href)) {
    return(list(path = href, child_base = sub("[^/]*$", "", href)))
  }
  href <- sub("^\\./", "", href)
  if (grepl("^https?://", base_path)) {
    path <- paste0(sub("/?$", "/", base_path), href)
    return(list(path = path, child_base = sub("[^/]*$", "", path)))
  }
  path <- if (startsWith(href, "/")) href else file.path(base_path, href)
  return(list(path = path, child_base = dirname(path)))
}

# Recursively collect every Item under a catalog/collection/item.  Items and
# children held in memory (attrs set by add_item()/add_child()) are used
# directly; otherwise, when resolve = TRUE, links are followed and documents
# read from disk/HTTP.  bbox/datetime_range prune child subtrees whose
# collection extent cannot match, so large on-disk catalogs do not read every
# item file.  collection_id records the enclosing collection for items whose
# own `collection` field is unset.
collect_items <- function(
  x,
  resolve = TRUE,
  base_path = ".",
  collection_id = NULL,
  collections = NULL,
  bbox = NULL,
  datetime_range = NULL
) {
  if (inherits(x, "stac_item")) {
    return(stats::setNames(list(x), x$id))
  }
  if (!inherits(x, "stac_catalog")) {
    cli::cli_abort(
      "'x' must be a stac_catalog, stac_collection, or stac_item object"
    )
  }
  # When the object was read from a file/URL, resolve its relative links
  # against that source unless the caller gave an explicit base_path
  base_path <- effective_base_path(x, base_path)

  out <- list()
  stored_items <- attr(x, "stac_items")
  stored_children <- attr(x, "stac_children")

  if (!is.null(stored_items)) {
    out <- c(out, stored_items)
  }
  if (!is.null(stored_children)) {
    child_collection_id <- if (inherits(x, "stac_collection")) {
      x$id
    } else {
      collection_id
    }
    for (child in stored_children) {
      if (
        !is.null(collections) && inherits(child, "stac_collection") &&
          !(child$id %in% collections)
      ) {
        next
      }
      out <- c(out, collect_items(
        child,
        resolve = resolve,
        base_path = base_path,
        collection_id = child_collection_id,
        collections = collections,
        bbox = bbox,
        datetime_range = datetime_range
      ))
    }
  }

  if (is.null(stored_items) && is.null(stored_children) && resolve &&
    !is.null(x$links)) {
    item_links <- Filter(
      function(l) inherits(l, "stac_link") && l$rel == "item",
      x$links
    )
    child_links <- Filter(
      function(l) inherits(l, "stac_link") && l$rel == "child",
      x$links
    )

    # Fetch all item documents at this level in parallel
    if (length(item_links) > 0) {
      item_paths <- vapply(
        item_links,
        function(l) resolve_href(l$href, base_path)$path,
        character(1)
      )
      for (item in fetch_stac_many(item_paths)) {
        if (inherits(item, "stac_item")) {
          out <- c(out, list(item))
        }
      }
    }

    # Fetch all child documents in parallel, then prune and recurse
    if (length(child_links) > 0) {
      child_info <- lapply(child_links, function(l) {
        r <- resolve_href(l$href, base_path)
        list(path = r$path, child_base = r$child_base)
      })
      child_paths <- vapply(child_info, function(i) i$path, character(1))
      fetched <- fetch_stac_many(child_paths)
      for (i in seq_along(child_info)) {
        child <- fetched[[i]]
        if (!inherits(child, "stac_catalog")) {
          next
        }
        # Prune child collections outside a collections filter.  search_items()
        # retries the walk unpruned if this yields nothing, because an Item's
        # `collection` can differ from its containing collection's id.
        if (
          !is.null(collections) && inherits(child, "stac_collection") &&
            !(child$id %in% collections)
        ) {
          next
        }
        # Prune subtrees whose declared extent cannot match the query
        if (!is.null(bbox) && !extent_matches_bbox(child$extent, bbox)) {
          next
        }
        if (
          !is.null(datetime_range) &&
            !extent_matches_range(child$extent, datetime_range)
        ) {
          next
        }
        child_collection_id <- if (inherits(child, "stac_collection")) {
          child$id
        } else {
          collection_id
        }
        out <- c(out, collect_items(
          child,
          resolve = TRUE,
          base_path = child_info[[i]]$child_base,
          collection_id = child_collection_id,
          collections = collections,
          bbox = bbox,
          datetime_range = datetime_range
        ))
      }
    }
  }

  if (!is.null(collection_id) && length(out) > 0) {
    out <- lapply(out, function(item) {
      if (is.null(item$collection)) {
        item$collection <- collection_id
      }
      return(item)
    })
  }
  if (length(out) > 0) {
    ids <- vapply(out, function(item) item$id %||% "", character(1))
    out <- out[!duplicated(ids)]
    out <- stats::setNames(out, vapply(out, function(item) item$id, character(1)))
  }
  return(out)
}


# --- extent pruning ----------------------------------------------------------

extent_spatial_bboxes <- function(extent) {
  if (is.null(extent)) {
    return(list())
  }
  e <- if (inherits(extent, "Extent")) as.list(extent) else extent
  spatial <- e$spatial
  spatial <- if (inherits(spatial, "SpatialExtent")) {
    as.list(spatial)
  } else {
    spatial
  }
  return(spatial$bbox %||% list())
}

extent_time_intervals <- function(extent) {
  if (is.null(extent)) {
    return(list())
  }
  e <- if (inherits(extent, "Extent")) as.list(extent) else extent
  temporal <- e$temporal
  temporal <- if (inherits(temporal, "TemporalExtent")) {
    as.list(temporal)
  } else {
    temporal
  }
  return(temporal$interval %||% list())
}

# Can a collection extent possibly contain a query bbox?  True when the
# extent is unknown or any of its bboxes overlaps the query.
extent_matches_bbox <- function(extent, query_bbox) {
  bboxes <- extent_spatial_bboxes(extent)
  if (length(bboxes) == 0L) {
    return(TRUE)
  }
  for (b in bboxes) {
    if (is.numeric(b) && length(b) >= 4L && bbox_overlaps(b[1:4], query_bbox)) {
      return(TRUE)
    }
  }
  return(FALSE)
}

# Can a collection extent possibly overlap a query time range c(start, end)?
extent_matches_range <- function(extent, query_range) {
  intervals <- extent_time_intervals(extent)
  if (length(intervals) == 0L) {
    return(TRUE)
  }
  for (iv in intervals) {
    s <- if (is.null(iv[[1]]) || length(iv) < 1L) {
      -Inf
    } else {
      parse_stac_datetime(iv[[1]])
    }
    e <- if (length(iv) < 2L || is.null(iv[[2]])) Inf else parse_stac_datetime(iv[[2]])
    if (isTRUE(s <= query_range[2] && e >= query_range[1])) {
      return(TRUE)
    }
  }
  return(FALSE)
}


# --- item filter -------------------------------------------------------------

item_matches <- function(item, query) {
  if (!is.null(query$ids) && !(item$id %in% query$ids)) {
    return(FALSE)
  }
  if (!is.null(query$collections)) {
    collection <- item$collection %||% NA_character_
    if (!(collection %in% query$collections)) {
      return(FALSE)
    }
  }
  if (!is.null(query$extensions)) {
    declared <- item$stac_extensions %||% character()
    if (!all(query$extensions %in% declared)) {
      return(FALSE)
    }
  }
  if (!is.null(query$geom)) {
    # a spatial query needs a geometry; the bbox pre-filter avoids the
    # geometry intersection test for items that cannot match
    if (is.null(item$geometry)) {
      return(FALSE)
    }
    if (
      !is.null(query$bbox) &&
        (is.null(item$bbox) || !bbox_overlaps(item$bbox[1:4], query$bbox))
    ) {
      return(FALSE)
    }
    geom <- sf::st_set_crs(item_sfc(item), 4326)
    if (!isTRUE(sf::st_intersects(geom, query$geom, sparse = FALSE)[1L, 1L])) {
      return(FALSE)
    }
  }
  if (!is.null(query$range)) {
    r <- item_time_range(item)
    if (!isTRUE(r[1] <= query$range[2] && r[2] >= query$range[1])) {
      return(FALSE)
    }
  }
  if (!is.null(query$properties)) {
    props <- item$properties %||% list()
    for (key in names(query$properties)) {
      if (!match_property(props[[key]], query$properties[[key]])) {
        return(FALSE)
      }
    }
  }
  if (!is.null(query$predicate) && !isTRUE(query$predicate(item))) {
    return(FALSE)
  }
  return(TRUE)
}
