#' Create a STAC Item from a Terra SpatRaster Object
#'
#' @description
#' Creates a STAC Item from a `terra` `SpatRaster` object. Automatically
#' extracts spatial metadata including geometry, bbox, CRS, and optionally band
#' information and statistics.
#'
#' @param terra_obj A `SpatRaster` object (from the `terra` package).
#' @param href (character, optional) URI for the main raster asset. If provided,
#'   the raster is added as an asset and `id` is derived from the basename when
#'   not explicitly set. If NULL, no asset is added, a warning is issued, and
#'   `id` must be supplied.
#' @param id (character, optional) Item ID. If NULL, derived from `href` basename.
#' @param datetime (character, POSIXct/POSIXlt, or Date, optional) The item
#'   datetime as an RFC 3339 UTC string or an R date/time object. If NULL and
#'   neither `start_datetime` nor `end_datetime` is given, uses current time.
#' @param start_datetime (character, POSIXct/POSIXlt, or Date, optional) Start of
#'   the time range the item covers, for an item with no single `datetime`.
#' @param end_datetime (character, POSIXct/POSIXlt, or Date, optional) End of the
#'   time range the item covers, for an item with no single `datetime`.
#' @param properties (list, optional) Additional properties for the item.
#' @param assets (list, optional) Additional assets beyond the main raster, each
#'   a list with `href` and, optionally, `title`, `type`, and `roles`. The main
#'   raster is added as an asset only when `href` is supplied; when `href` is
#'   NULL, the item carries only the assets given here.
#' @param asset_key (character, optional) Key name for the main raster asset.
#'   Default is "data".
#' @param asset_roles (character vector, optional) Roles for the main raster asset.
#'   Default is c("data").
#' @param add_raster_bands (logical, optional) If TRUE, adds raster extension with
#'   band metadata. Default is TRUE.

#' @param calculate_statistics (logical, optional) If TRUE, calculates band
#'   statistics (min, max, mean, stddev). Can be slow for large rasters. Default
#'   is FALSE.
#' @param reproject_to_wgs84 (logical, optional) If TRUE and raster is not in
#'   WGS84, reprojects the bbox geometry to WGS84 (EPSG:4326). STAC requires
#'   WGS84. Default is TRUE.
#' @param ... Additional arguments passed to `stac_item()`.
#'
#' @details
#' **STAC CRS Requirement:**
#' STAC Items must use WGS84 (EPSG:4326) for geometry and bbox. If your raster
#' uses a different CRS, the geometry will be reprojected automatically when
#' `reproject_to_wgs84 = TRUE`.
#'
#' Raster band nodata values are read from local source files when their
#' original band indices can be determined. Otherwise, nodata is omitted.
#'
#' @return A STAC Item object with the raster metadata.
#'
#' @examples
#' \dontrun{
#' library(terra)
#'
#' r <- rast("path/to/image.tif")
#'
#' item <- item_from_terra(
#'   r,
#'   href = "path/to/image.tif",
#'   datetime = "2023-06-15T10:30:00Z"
#' )
#'
#' item <- item_from_terra(
#'   r,
#'   href = "https://example.com/image.tif",
#'   id = "LC08_001",
#'   datetime = "2023-06-15T10:30:00Z",
#'   properties = list(platform = "landsat-8"),
#'   calculate_statistics = TRUE
#' )
#' }
#'
#' @export
item_from_terra <- function(
  terra_obj,
  href = NULL,
  id = NULL,
  datetime = NULL,
  properties = list(),
  assets = list(),
  asset_key = "data",
  asset_roles = c("data"),
  add_raster_bands = TRUE,
  calculate_statistics = FALSE,
  reproject_to_wgs84 = TRUE,
  start_datetime = NULL,
  end_datetime = NULL,
  ...
) {
  if (!requireNamespace("terra", quietly = TRUE)) {
    cli::cli_abort(c(
      "Package 'terra' is required.",
      "i" = "Install with: install.packages('terra')"
    ))
  }
  if (!requireNamespace("sf", quietly = TRUE)) {
    cli::cli_abort(c(
      "Package 'sf' is required.",
      "i" = "Install with: install.packages('sf')"
    ))
  }

  if (!inherits(terra_obj, "SpatRaster")) {
    cli::cli_abort("'terra_obj' must be a SpatRaster object")
  }

  # Generate ID from href if not provided
  if (is.null(id)) {
    if (!is.null(href)) {
      id <- tools::file_path_sans_ext(basename(href))
    } else {
      cli::cli_abort("'id' is required when 'href' is not provided")
    }
  }

  # Use current time if no datetime of any kind is provided. A range
  # (`start_datetime`/`end_datetime`) stands in for `datetime`, so filling one
  # in here would make `stac_item()` warn and discard the range.
  if (is.null(datetime) && is.null(start_datetime) && is.null(end_datetime)) {
    datetime <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ")
    cli::cli_warn("No datetime provided, using current time")
  }

  # Extract spatial metadata
  spatial_meta <- extract_terra_spatial_metadata(terra_obj, reproject_to_wgs84)

  # Create the item
  item <- stac_item(
    id = id,
    geometry = spatial_meta$geometry,
    bbox = spatial_meta$bbox,
    datetime = datetime,
    start_datetime = start_datetime,
    end_datetime = end_datetime,
    properties = properties,
    ...
  )

  # Add the main raster as an asset if href provided
  if (!is.null(href)) {
    src <- terra::sources(terra_obj)
    has_local <- length(src) > 0 && nchar(src[1]) > 0 && file.exists(src[1])
    # The href may be the future remote location of the asset, so inspect the
    # local file backing the SpatRaster for the COG check instead
    media_file <- if (has_local) src[1] else href

    item <- add_asset(
      item,
      key = asset_key,
      href = normalize_href(href),
      type = get_media_type(media_file),
      roles = asset_roles
    )
  } else {
    # An asset needs a URI, so without `href` there is nothing to attach the
    # raster to. raster:bands is defined on assets, so the bands go with it;
    # one warning covers both rather than reporting the same cause twice.
    cli::cli_warn(c(
      "The raster was not added as an asset: {.arg href} was not provided.",
      i = if (add_raster_bands) {
        "{.field raster:bands} is defined on assets, so the bands were skipped as well."
      },
      i = "Supply {.arg href} to attach the raster as the {.field {asset_key}} asset."
    ))
  }

  # Add any additional assets
  if (length(assets) > 0) {
    for (asset_name in names(assets)) {
      asset <- assets[[asset_name]]
      item <- add_asset(
        item,
        key = asset_name,
        href = asset$href,
        title = asset$title,
        type = asset$type,
        roles = asset$roles
      )
    }
  }

  # Extract and add band information. raster:bands lives on an asset, so it
  # needs the main asset to have been added via `href`; the missing asset is
  # reported above.
  if (add_raster_bands && !is.null(href)) {
    bands <- bands_from_terra(
      terra_obj,
      calculate_statistics = calculate_statistics
    )
    item <- add_raster_extension(
      item,
      bands = bands,
      asset_key = asset_key
    )
  }

  # Add projection extension if CRS is not WGS84
  crs <- terra::crs(terra_obj, describe = TRUE)
  if (!isTRUE(crs$code == 4326L)) {
    item <- add_projection_metadata_terra(item, terra_obj)
  }

  return(item)
}


#' Create a STAC Item from an sf Object
#'
#' @description
#' Creates a STAC Item from an sf (simple features) object.
#'
#' @param sf_obj An sf object (point, line, polygon, etc.).
#' @param id (character, required) Item ID.
#' @param datetime (character, POSIXct/POSIXlt, or Date, required) The item
#'   datetime as an RFC 3339 UTC string or an R date/time object.
#' @param properties (list, optional) Additional properties for the item.
#' @param href (character, optional) If provided, creates an asset pointing
#'   to the original file.
#' @param ... Additional arguments passed to `stac_item()`.
#'
#' @return A STAC Item object.
#'
#' @examples
#' \dontrun{
#' library(sf)
#'
#' # Read a shapefile
#' polygon <- st_read("boundary.shp")
#'
#' # Create STAC item
#' item <- item_from_sf(
#'   polygon,
#'   id = "study-area",
#'   datetime = "2023-01-01T00:00:00Z",
#'   properties = list(title = "Study Area Boundary")
#' )
#' }
#'
#' @export
item_from_sf <- function(
  sf_obj,
  id,
  datetime,
  properties = list(),
  href = NULL,
  ...
) {
  if (!requireNamespace("sf", quietly = TRUE)) {
    cli::cli_abort(c(
      "Package 'sf' is required.",
      "i" = "Install with: install.packages('sf')"
    ))
  }

  if (!inherits(sf_obj, "sf")) {
    cli::cli_abort("'sf_obj' must be an sf object")
  }

  # Convert to WGS84 if necessary. Compare CRS objects rather than EPSG codes:
  # st_crs(x)$epsg is NA for any CRS not given as an EPSG code, OGC:CRS84
  # included even though it is WGS84 longitude/latitude, and NA != 4326 is NA,
  # which is not a usable condition.
  crs <- sf::st_crs(sf_obj)
  if (is.na(crs)) {
    cli::cli_abort(c(
      "{.arg sf_obj} has no CRS.",
      "i" = "STAC geometries are WGS84 longitude/latitude, so the CRS is
             needed to check whether the coordinates must be transformed.",
      ">" = "Set it with {.code sf::st_crs(sf_obj) <- <crs>}."
    ))
  }
  if (crs != sf::st_crs(4326)) {
    sf_obj <- sf::st_transform(sf_obj, 4326)
  }

  # Use the same unioned geometry for both the footprint and its bbox.
  geom <- stac_sfc_from_sf(sf_obj)
  geom_geojson <- stac_geometry_from_sfc(geom)
  bbox_vec <- bbox_from_sf(geom)

  # Create item
  item <- stac_item(
    id = id,
    geometry = geom_geojson,
    bbox = bbox_vec,
    datetime = datetime,
    properties = properties,
    ...
  )

  # Add asset if href provided
  if (!is.null(href)) {
    item <- add_asset(
      item,
      key = "source",
      href = normalize_href(href),
      type = get_media_type(href),
      roles = c("data")
    )
  }

  return(item)
}


#' Convert sf Geometry to GeoJSON
#'
#' @description
#' Converts an sf object's geometry to a [stac_geometry()] S3 object.
#' If the sf object contains multiple features, they are unioned into a single
#' geometry, since a STAC item has one geometry.
#'
#' @param sf_obj An sf object.
#'
#' @return A `stac_geometry` S3 object.
#'
#' @examples
#' \dontrun{
#' library(sf)
#'
#' polygon <- st_read("boundary.shp")
#' geometry <- geometry_from_sf(polygon)
#' geometry$type
#' }
#'
#' @export
geometry_from_sf <- function(sf_obj) {
  if (!requireNamespace("sf", quietly = TRUE)) {
    cli::cli_abort("Package 'sf' is required")
  }

  return(stac_geometry_from_sfc(stac_sfc_from_sf(sf_obj)))
}

stac_sfc_from_sf <- function(sf_obj) {
  # Drop the attribute columns up front. sf_geojson(atomise = TRUE) only omits
  # the Feature wrapper for an sf object that has no attributes; given one that
  # does, it returns a whole Feature (properties included), which is not a
  # valid STAC item geometry. Working from the sfc sidesteps that entirely.
  geom <- sf::st_geometry(sf_obj)

  if (length(geom) == 0) {
    cli::cli_abort("'sf_obj' has no geometries")
  }

  # A STAC item has one geometry — union multiple features into one
  if (length(geom) > 1) {
    geom <- sf::st_union(geom)
  }

  # st_union of heterogeneous geometry types (e.g. polygon + point) returns an
  # sfc of length > 1 rather than a single GeometryCollection, and sfc_geojson
  # then emits one JSON object per geometry, which fromJSON cannot parse. Wrap
  # any remaining multiple geometries in an explicit GeometryCollection.
  if (length(geom) > 1) {
    geom <- sf::st_sfc(
      sf::st_geometrycollection(geom),
      crs = sf::st_crs(geom)
    )
  }
  return(geom)
}

stac_geometry_from_sfc <- function(geom) {
  if (!requireNamespace("geojsonsf", quietly = TRUE)) {
    cli::cli_abort(c(
      "Package 'geojsonsf' is required.",
      "i" = "Install with: install.packages('geojsonsf')"
    ))
  }

  geojson_str <- geojsonsf::sfc_geojson(geom)
  return(as_stac_geometry(jsonlite::fromJSON(
    geojson_str,
    simplifyVector = FALSE
  )))
}


#' Calculate Bounding Box from sf Object
#'
#' @description
#' Calculates a bounding box from an sf object in the format required by STAC.
#'
#' @param sf_obj An sf object.
#'
#' @return A numeric vector of length 4: c(west, south, east, north).
#'
#' @noRd
bbox_from_sf <- function(sf_obj) {
  if (!requireNamespace("sf", quietly = TRUE)) {
    cli::cli_abort("Package 'sf' is required")
  }

  bbox <- sf::st_bbox(sf_obj)
  return(c(bbox["xmin"], bbox["ymin"], bbox["xmax"], bbox["ymax"]))
}


#' Extract Spatial Metadata from a Terra SpatRaster
#'
#' @description
#' Internal function to extract spatial metadata (geometry, bbox) from a
#' `SpatRaster` object.
#'
#' @param terra_obj A `SpatRaster` object.
#' @param reproject_to_wgs84 If TRUE, reprojects to WGS84.
#'
#' @return A list with geometry and bbox.
#'
#' @noRd
extract_terra_spatial_metadata <- function(
  terra_obj,
  reproject_to_wgs84 = TRUE
) {
  # terra reports a missing CRS as "", which st_crs() rejects outright, so
  # normalise it to an NA crs and let the check below report it properly.
  crs_wkt <- terra::crs(terra_obj)
  crs <- if (is.na(crs_wkt) || !nzchar(crs_wkt)) {
    sf::st_crs(NA)
  } else {
    sf::st_crs(crs_wkt)
  }
  bbox_sfc <- sf::st_as_sfc(
    sf::st_bbox(
      c(
        xmin = terra::xmin(terra_obj),
        ymin = terra::ymin(terra_obj),
        xmax = terra::xmax(terra_obj),
        ymax = terra::ymax(terra_obj)
      ),
      crs = crs
    )
  )
  bbox_sf <- sf::st_as_sf(data.frame(geometry = bbox_sfc))

  if (reproject_to_wgs84) {
    if (is.na(crs)) {
      cli::cli_abort(c(
        "{.arg terra_obj} has no CRS.",
        "i" = "STAC geometries are WGS84 longitude/latitude, so the CRS is
               needed to transform the raster extent.",
        ">" = "Set it with {.code terra::crs(terra_obj) <- <crs>}, or pass
               {.code reproject_to_wgs84 = FALSE} if it is already
               longitude/latitude."
      ))
    }
    if (crs != sf::st_crs(4326)) {
      bbox_sf <- sf::st_transform(bbox_sf, 4326)
    }
  }

  return(list(
    geometry = geometry_from_sf(bbox_sf),
    bbox = bbox_from_sf(bbox_sf)
  ))
}


#' Add Projection Extension Metadata from a Terra SpatRaster
#'
#' @description
#' Reads the CRS and grid geometry from a `SpatRaster` and hands them to
#' [add_projection_extension()].
#'
#' @param item A STAC Item object.
#' @param terra_obj A `SpatRaster` object.
#'
#' @return The modified STAC Item.
#'
#' @noRd
add_projection_metadata_terra <- function(item, terra_obj) {
  # proj:code is an authority:code string, so codes from authorities other than
  # EPSG (such as OGC:CRS84) are recorded as well. It is left out when terra
  # cannot name an authority for the CRS, which is normal for a raster carrying
  # only a WKT definition.
  described <- terra::crs(terra_obj, describe = TRUE)
  code <- NULL
  if (
    !is.na(described$authority) &&
      !is.na(described$code) &&
      nzchar(described$authority) &&
      nzchar(described$code)
  ) {
    code <- paste0(described$authority, ":", described$code)
  }

  # terra returns "" for a raster with no CRS set. There is then no projection
  # to record, so the extension is left off rather than declared with empty
  # fields.
  wkt2 <- terra::crs(terra_obj)
  if (!nzchar(wkt2)) {
    wkt2 <- NULL
  }
  if (is.null(code) && is.null(wkt2)) {
    return(item)
  }

  ext <- terra::ext(terra_obj)

  return(add_projection_extension(
    item,
    code = code,
    wkt2 = wkt2,
    bbox = as.vector(ext)[c(1, 3, 2, 4)],
    shape = c(terra::nrow(terra_obj), terra::ncol(terra_obj)),
    transform = c(
      terra::xres(terra_obj), # xscale
      0, # row rotation
      ext$xmin, # top-left x
      0, # column rotation
      -terra::yres(terra_obj), # pixel height (negative for north up)
      ext$ymax # top-left y
    )
  ))
}


#' Normalize an href for use in a STAC asset
#'
#' @description
#' Expands local file paths (e.g. `~/...`) to absolute paths so they are valid
#' URIs. Remote URLs (containing `://`) are returned unchanged.
#'
#' @param href A file path or URL string.
#'
#' @return A normalized path or unchanged URL string.
#'
#' @noRd
normalize_href <- function(href) {
  if (!grepl("://", href, fixed = TRUE)) {
    href <- normalizePath(href, mustWork = FALSE)
    href <- gsub("\\\\", "/", href)
  }
  return(href)
}


#' Get Media Type for File
#'
#' @description
#' Determines the appropriate MIME type for a file based on extension.
#' For GeoTIFF files that exist locally, checks whether the file is a
#' Cloud Optimized GeoTIFF and appends "; profile=cloud-optimized" if so.
#'
#' @param file File path or URL.
#'
#' @return Media type string.
#'
#' @noRd
get_media_type <- function(file) {
  # Drop any query string or fragment so signed URLs still yield an extension
  ext <- tolower(tools::file_ext(sub("[?#].*$", "", file)))

  base_type <- switch(
    ext,
    "tif" = "image/tiff; application=geotiff",
    "tiff" = "image/tiff; application=geotiff",
    "nc" = "application/x-netcdf",
    "hdf" = "application/x-hdf",
    "hdf5" = "application/x-hdf5",
    "h5" = "application/x-hdf5",
    "json" = "application/json",
    "geojson" = "application/geo+json",
    # No registered shapefile type exists. A .shp is only usable alongside its
    # .dbf/.shx/.prj siblings, so the zipped-bundle convention is used. .zip is
    # deliberately not mapped, since a zip need not contain a shapefile.
    "shp" = "application/zipped-shapefile",
    "png" = "image/png",
    "jpg" = "image/jpeg",
    "jpeg" = "image/jpeg",
    "las" = "application/vnd.las",
    "laz" = "application/vnd.laszip",
    "application/octet-stream" # Default
  )

  if (ext %in% c("tif", "tiff") && is_cog(file)) {
    base_type <- paste0(base_type, "; profile=cloud-optimized")
  }

  # Of the point cloud types only COPC is listed in the STAC best practices;
  # the LAS and LAZ types above follow the convention it was derived from.
  if (is_copc(file)) {
    base_type <- "application/vnd.laszip+copc"
  }

  return(base_type)
}


#' Check whether a file is a Cloud Optimized Point Cloud
#'
#' @description
#' Recognises the `.copc.laz` naming convention that COPC files use. Unlike
#' `is_cog()`, this is a name check rather than a structural one, so it works
#' for remote URLs as well as local files.
#'
#' @param file File path or URL.
#'
#' @return Logical scalar.
#'
#' @noRd
is_copc <- function(file) {
  return(grepl("\\.copc\\.laz$", basename(file), ignore.case = TRUE))
}


#' Check whether a local GeoTIFF is a Cloud Optimized GeoTIFF
#'
#' @description
#' Uses GDAL structural metadata to detect the COG layout flag. Returns FALSE
#' for remote URLs or files that cannot be read.
#'
#' @param file File path (local only; URLs return FALSE).
#'
#' @return Logical scalar.
#'
#' @noRd
is_cog <- function(file) {
  # Checking a URL would make GDAL attempt a network request; the structural
  # check is only meaningful for local files, so short-circuit for URLs
  if (grepl("://", file, fixed = TRUE)) {
    return(FALSE)
  }
  result <- tryCatch(
    {
      info <- sf::gdal_utils("info", source = file, quiet = TRUE)
      # gdal_utils returns character(0) rather than erroring for unreadable
      # files, so grepl() can yield logical(0); isTRUE() coerces to FALSE
      isTRUE(grepl("LAYOUT=COG", info, fixed = TRUE))
    },
    error = function(e) {
      return(FALSE)
    }
  )
  return(result)
}


#' Create Collection Extent from Multiple Items
#'
#' @description
#' Calculates the spatial and temporal extent for a collection from a list of items.
#'
#' Non-spatial items (those with `geometry = NULL` and therefore no `bbox`) are
#' skipped for the spatial extent with a message; their datetimes still count
#' towards the temporal extent. If no item has a `bbox`, an error is raised.
#'
#' @param items A list of STAC Item objects.
#'
#' @return A list with spatial and temporal extent suitable for `stac_collection()`.
#'
#' @examples
#' \dontrun{
#' items <- list(item1, item2, item3)
#' extent <- extent_from_items(items)
#'
#' collection <- stac_collection(
#'   id = "my-collection",
#'   description = "Collection of items",
#'   license = "CC0-1.0",
#'   extent = extent
#' )
#' }
#'
#' @export
extent_from_items <- function(items) {
  if (length(items) == 0) {
    cli::cli_abort("No items provided")
  }
  if (!all(vapply(items, inherits, logical(1), "stac_item"))) {
    cli::cli_abort("'items' must be a list of stac_item objects")
  }

  # Non-spatial items carry no bbox and contribute nothing to the spatial
  # extent; drop them here rather than crashing on NULL below
  has_bbox <- !vapply(items, function(item) is.null(item$bbox), logical(1))
  if (!any(has_bbox)) {
    cli::cli_abort(c(
      "No items with a 'bbox' found.",
      i = "Cannot derive a spatial extent from non-spatial items (geometry = NULL)."
    ))
  }
  if (!all(has_bbox)) {
    cli::cli_inform(c(
      "Skipping {sum(!has_bbox)} non-spatial item{?s} without a 'bbox'.",
      i = "They contribute nothing to the spatial extent."
    ))
  }

  # Extract all bboxes, normalising 3D bboxes to their 2D footprint
  # (a 6-element bbox is west, south, min_elev, east, north, max_elev)
  bboxes <- lapply(items[has_bbox], function(item) {
    b <- item$bbox
    if (length(b) == 6L) b[c(1L, 2L, 4L, 5L)] else b[1:4]
  })

  # Calculate overall spatial extent
  xmins <- sapply(bboxes, function(b) {
    return(b[1])
  })
  ymins <- sapply(bboxes, function(b) {
    return(b[2])
  })
  xmaxs <- sapply(bboxes, function(b) {
    return(b[3])
  })
  ymaxs <- sapply(bboxes, function(b) {
    return(b[4])
  })

  overall_bbox <- c(
    min(xmins),
    min(ymins),
    max(xmaxs),
    max(ymaxs)
  )

  # Extract all datetimes
  datetimes <- character()

  for (item in items) {
    if (
      !is.null(item$properties[["datetime"]]) &&
        item$properties[["datetime"]] != "null"
    ) {
      datetimes <- c(datetimes, item$properties[["datetime"]])
    } else if (!is.null(item$properties[["start_datetime"]])) {
      datetimes <- c(datetimes, item$properties[["start_datetime"]])
    }

    if (!is.null(item$properties[["end_datetime"]])) {
      datetimes <- c(datetimes, item$properties[["end_datetime"]])
    }
  }

  if (length(datetimes) == 0) {
    cli::cli_abort("No datetime information found in items")
  }

  # Compare exact datetime keys, keeping the first original string on ties.
  temporal_start <- temporal_end <- datetimes[[1L]]
  start_key <- end_key <- parse_stac_datetime(temporal_start)
  for (datetime in datetimes[-1L]) {
    key <- parse_stac_datetime(datetime)
    if (key < start_key) {
      temporal_start <- datetime
      start_key <- key
    }
    if (key > end_key) {
      temporal_end <- datetime
      end_key <- key
    }
  }

  # If all datetimes denote the same instant, use NULL for end (ongoing).
  if (start_key == end_key) {
    temporal_end <- NULL
  }

  return(stac_extent(
    spatial_bbox = list(overall_bbox),
    temporal_interval = list(list(temporal_start, temporal_end))
  ))
}


#' Extract Raster Band Metadata from a Terra SpatRaster
#'
#' @description
#' Extracts band metadata from a `SpatRaster` object. Creates band objects with
#' data type and spatial resolution, optionally calculating statistics.
#'
#' @param terra_obj A `SpatRaster` object (from the `terra` package).
#' @param calculate_statistics (logical, optional) If TRUE, calculates min, max,
#'   mean, and standard deviation for each band. Default is FALSE.
#' @param sample_size (integer, optional) Number of pixels to sample per band
#'   when calculating statistics. Default is 1000 pixels.
#'
#' @return A list of raster band objects, one per band.
#'
#' @export
bands_from_terra <- function(
  terra_obj,
  calculate_statistics = FALSE,
  sample_size = 1000L
) {
  if (!requireNamespace("terra", quietly = TRUE)) {
    cli::cli_abort(c(
      "Package 'terra' is required.",
      "i" = "Install with: install.packages('terra')"
    ))
  }

  if (!inherits(terra_obj, "SpatRaster")) {
    cli::cli_abort("'terra_obj' must be a SpatRaster object")
  }

  spatial_resolution <- mean(terra::res(terra_obj))
  n_bands <- terra::nlyr(terra_obj)

  data_types <- vapply(
    seq_len(n_bands),
    function(i) {
      return(terra_dtype(terra::datatype(terra_obj)[i]))
    },
    character(1)
  )

  nodata <- terra_band_nodata(terra_obj, n_bands)
  bands <- vector("list", n_bands)

  for (i in seq_len(n_bands)) {
    band <- raster_band(
      nodata = nodata[[i]],
      data_type = data_types[[i]],
      spatial_resolution = spatial_resolution
    )

    if (calculate_statistics) {
      if (!is.null(sample_size)) {
        vals <- as.vector(
          terra::spatSample(terra_obj[[i]], sample_size, as.df = FALSE)
        )
      } else {
        vals <- as.vector(terra::values(terra_obj[[i]]))
      }

      if (length(vals) > 0) {
        band$statistics <- raster_statistics(
          minimum = min(vals, na.rm = TRUE),
          maximum = max(vals, na.rm = TRUE),
          mean = mean(vals, na.rm = TRUE),
          stddev = stats::sd(vals, na.rm = TRUE),
          valid_percent = 100 * length(vals[!is.na(vals)]) / length(vals)
        )
      }
    }

    bands[[i]] <- band
  }

  return(bands)
}


#' Map terra datatype string to STAC raster data type string
#'
#' @noRd
terra_dtype <- function(dt) {
  return(switch(
    dt,
    "INT1U" = "uint8",
    "INT2U" = "uint16",
    "INT2S" = "int16",
    "INT4U" = "uint32",
    "INT4S" = "int32",
    "FLT4S" = "float32",
    "FLT8S" = "float64",
    "other"
  ))
}


# terra's layer order may differ from the on-disk band order, even for a
# single source. Do not infer band IDs from layer positions or names.
terra_band_nodata <- function(terra_obj, n_bands) {
  nodata <- vector("list", n_bands)
  layers <- tryCatch(
    terra::sources(terra_obj, bands = TRUE),
    error = \(e) NULL
  )
  if (
    !is.data.frame(layers) ||
      nrow(layers) != n_bands ||
      !is.character(layers[["source"]]) ||
      !is.numeric(layers[["bands"]])
  ) {
    # Older terra versions may not expose the layer-to-band mapping.
    return(nodata)
  }

  source <- layers[["source"]]
  band <- layers[["bands"]]
  # Do not probe remote or non-file GDAL sources for optional metadata.
  local <- file.exists(source) &
    is.finite(band) &
    band >= 1 &
    band == trunc(band)

  for (idx in split(which(local), source[local])) {
    vals <- gdal_band_nodata(source[idx[1L]])
    nodata[idx] <- vals[band[idx]]
  }
  return(nodata)
}

gdal_band_nodata <- function(file) {
  bands <- tryCatch(
    {
      info <- suppressWarnings(sf::gdal_utils(
        "info",
        source = file,
        options = "-json",
        quiet = TRUE
      ))
      jsonlite::fromJSON(
        info,
        simplifyVector = FALSE,
        # Do not round integer sentinels that cannot be represented as doubles.
        bigint_as_char = TRUE
      )[["bands"]]
    },
    error = \(e) NULL
  )
  # Check the explicit band IDs before using them as positions in the list.
  if (
    !is.list(bands) ||
      !all(vapply(bands, is.list, logical(1))) ||
      !identical(lapply(bands, \(b) b[["band"]]), as.list(seq_along(bands)))
  ) {
    return(list())
  }
  return(lapply(bands, \(b) gdal_nodata_value(b[["noDataValue"]])))
}

gdal_nodata_value <- function(value) {
  if (length(value) != 1L) {
    return(NULL)
  }
  if (is.numeric(value) && is.finite(value)) {
    return(value)
  }
  # GDAL encodes nonfinite values as strings; use the Raster v1.1 spellings.
  if (is.character(value)) {
    return(switch(
      tolower(value),
      nan = "nan",
      inf = "inf",
      infinity = "inf",
      "-inf" = "-inf",
      "-infinity" = "-inf",
      NULL
    ))
  }
  return(NULL)
}
#' Generate a Thumbnail PNG from a Terra SpatRaster Object
#'
#' @description
#' Renders a `SpatRaster` object to a PNG image and returns a STAC asset
#' pointing to it. Multi-band rasters with 3 or more bands are rendered as an
#' RGB composite using the first three bands; single-band rasters are rendered
#' as greyscale.
#'
#' @param terra_obj A `SpatRaster` object (from the `terra` package).
#' @param path (character, required) File path for the output PNG.
#' @param width (integer) Image width in pixels. Default is 256.
#' @param height (integer) Image height in pixels. Default is 256.
#' @param title (character, optional) Title for the returned asset.
#' @param ... Additional arguments passed to `terra::plotRGB()` or
#'  `terra::plot()`.
#'
#' @return An S3 STAC asset with `href`, `type = "image/png"`, and
#'   `roles = c("overview")`.
#'
#' @examples
#' \dontrun{
#' library(terra)
#'
#' r <- rast(system.file("ex/logo.tif", package = "terra"))
#' asset <- thumbnail_from_terra(r, path = "thumbnail.png")
#'
#' item <- item_from_terra(r,
#'   href = "image.tif",
#'   datetime = "2023-01-01T00:00:00Z"
#' )
#' item <- add_asset(item, key = "thumbnail", asset = asset)
#' }
#'
#' @export
thumbnail_from_terra <- function(
  terra_obj,
  path,
  width = 256,
  height = 256,
  title = NULL,
  ...
) {
  if (!requireNamespace("terra", quietly = TRUE)) {
    cli::cli_abort(c(
      "Package 'terra' is required.",
      "i" = "Install with: install.packages('terra')"
    ))
  }
  if (!inherits(terra_obj, "SpatRaster")) {
    cli::cli_abort("'terra_obj' must be a SpatRaster object")
  }
  if (missing(path) || is.null(path) || nchar(path) == 0) {
    cli::cli_abort("'path' is required and must be a non-empty string")
  }

  grDevices::png(path, width = width, height = height)

  tryCatch(
    {
      n_bands <- terra::nlyr(terra_obj)

      if (n_bands >= 3L) {
        terra::plotRGB(terra_obj[[1:3]], ...)
      } else {
        terra::plot(terra_obj[[1]], axes = FALSE, legend = FALSE, ...)
      }
    },
    finally = {
      grDevices::dev.off()
    }
  )

  return(stac_asset(
    href = normalize_href(path),
    title = title,
    type = "image/png",
    roles = "thumbnail"
  ))
}


#' Generate a Thumbnail PNG from an sf Object
#'
#' @description
#' Renders the geometry of an `sf` object to a PNG image and returns a STAC
#' asset pointing to it.
#'
#' @param sf_obj An `sf` object.
#' @param path (character, required) File path for the output PNG.
#' @param width (integer) Image width in pixels. Default is 256.
#' @param height (integer) Image height in pixels. Default is 256.
#' @param title (character, optional) Title for the returned asset.
#' @param ... Additional arguments passed to `plot()`.
#'
#' @return An S3 STAC asset with `href`, `type = "image/png"`, and
#'   `roles = c("thumbnail")`.
#'
#' @examples
#' \dontrun{
#' library(sf)
#'
#' nc <- st_read(system.file("shape/nc.shp", package = "sf"), quiet = TRUE)
#' asset <- thumbnail_from_sf(nc, path = "thumbnail.png")
#'
#' item <- item_from_sf(nc, id = "nc", datetime = "2023-01-01T00:00:00Z")
#' item <- add_asset(item, key = "thumbnail", asset = asset)
#' }
#'
#' @export
thumbnail_from_sf <- function(
  sf_obj,
  path,
  width = 256,
  height = 256,
  title = NULL,
  ...
) {
  if (!requireNamespace("sf", quietly = TRUE)) {
    cli::cli_abort(c(
      "Package 'sf' is required.",
      "i" = "Install with: install.packages('sf')"
    ))
  }
  if (!inherits(sf_obj, "sf")) {
    cli::cli_abort("'sf_obj' must be an sf object")
  }
  if (missing(path) || is.null(path) || nchar(path) == 0) {
    cli::cli_abort("'path' is required and must be a non-empty string")
  }

  grDevices::png(path, width = width, height = height)
  tryCatch(
    {
      plot(sf::st_geometry(sf_obj), axes = FALSE, ...)
    },
    finally = {
      grDevices::dev.off()
    }
  )

  return(stac_asset(
    href = normalize_href(path),
    title = title,
    type = "image/png",
    roles = "thumbnail"
  ))
}
