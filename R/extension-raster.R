# add_raster_extension ----

#' Add Raster Extension to a STAC Item or Asset
#'
#' @description
#' Adds the Raster Extension to a STAC Item or modifies an asset to include
#' raster-specific metadata. The Raster Extension describes raster assets at the
#' band level with information such as data type, nodata values, scale/offset
#' transforms, and statistics.
#'
#' @param item A STAC Item object created with `stac_item()`.
#' @param bands A list of band objects created with `raster_band()`, or plain
#'   lists in the `raster:bands` JSON form (e.g. `list(data_type = "uint16",
#'   scale = 0.0001)`). Each band describes the characteristics of a
#'   single raster band (or layer). If the asset has multiple bands, provide a
#'   list with one entry per band in order.
#' @param asset_key (character, required) Key of the asset to add the bands
#'   to. Under the Raster extension, `raster:bands` is defined on assets (and
#'   on collection `item_assets`), not on item properties, so bands always
#'   land on an asset. Useful when different assets have different band
#'   structures.
#'
#' @details
#' ## Extension Schema URI
#' The Raster Extension v1.1.0 schema URI is:
#' `https://stac-extensions.github.io/raster/v1.1.0/schema.json`
#'
#' ## Band Object Fields
#' The band objects in `raster:bands` use their bare names, matching the
#' arguments of [raster_band()]:
#'
#' * `nodata`: Pixel values to be interpreted as nodata
#' * `data_type`: Data type of the band (e.g., "uint8", "int16", "float32")
#' * `unit`: Unit of measurement for pixel values
#' * `statistics`: Object with min, max, mean, stddev, valid_percent
#' * `sampling`: Pixel sampling method ("area" or "point")
#' * `bits_per_sample`: Actual number of bits used per sample
#' * `spatial_resolution`: Average spatial resolution in meters
#' * `scale`: Multiplicative scaling factor to convert DN to values
#' * `offset`: Additive offset to convert DN to values
#' * `histogram`: Histogram distribution of pixel values
#'
#' ## Scale and Offset
#' In remote sensing, raster data often stores raw Digital Numbers (DN) that
#' must be transformed to physical values using:
#'
#' **value = scale * DN + offset**
#'
#' For example, storing reflectance (0-1) as integers (0-10000) with
#' scale=0.0001.
#'
#' ## Data Types
#' Supported data type values include:
#' * `"int8"`, `"int16"`, `"int32"`, `"int64"`
#' * `"uint8"`, `"uint16"`, `"uint32"`, `"uint64"`
#' * `"float16"`, `"float32"`, `"float64"`
#' * `"cint16"`, `"cint32"` (complex integers)
#' * `"cfloat32"`, `"cfloat64"` (complex floats)
#' * `"other"` (for custom types)
#'
#' @return The modified STAC Item with raster extension fields added.
#'
#' @seealso
#' * [raster_band()] for creating band objects
#' * [raster_statistics()] for creating statistics objects
#' * [raster_histogram()] for creating histogram objects
#' * [add_asset()] for adding assets to items
#'
#' @references
#' Raster Extension Specification:
#' \url{https://github.com/stac-extensions/raster}
#'
#' @examples
#' # Create an item
#' item <- stac_item(
#'   id = "my-raster",
#'   geometry = list(type = "Point", coordinates = c(-105, 40)),
#'   bbox = c(-105, 40, -105, 40),
#'   datetime = "2023-01-01T00:00:00Z"
#' )
#'
#' # Add a single-band raster asset
#' band <- raster_band(
#'   nodata = 0,
#'   data_type = "uint16",
#'   spatial_resolution = 30,
#'   scale = 0.0001,
#'   offset = 0
#' )
#'
#' item <- item |>
#'   add_asset("data", href = "https://example.com/image.tif") |>
#'   add_raster_extension(bands = list(band), asset_key = "data")
#'
#' # Add multi-band raster with statistics
#' red_band <- raster_band(
#'   nodata = 0,
#'   data_type = "uint16",
#'   spatial_resolution = 10,
#'   scale = 0.0001,
#'   offset = -0.1,
#'   statistics = raster_statistics(
#'     minimum = 1,
#'     maximum = 10000,
#'     mean = 2500,
#'     stddev = 1200,
#'     valid_percent = 99.5
#'   )
#' )
#'
#' green_band <- raster_band(
#'   nodata = 0,
#'   data_type = "uint16",
#'   spatial_resolution = 10,
#'   scale = 0.0001,
#'   offset = -0.1
#' )
#'
#' item <- item |>
#'   add_asset(
#'     key = "visual",
#'     href = "https://example.com/image.tif",
#'     type = "image/tiff; application=geotiff",
#'     roles = c("data")
#'   ) |>
#'   add_raster_extension(
#'     bands = list(red_band, green_band),
#'     asset_key = "visual"
#'   )
#'
#' @export
add_raster_extension <- function(item, bands, asset_key) {
  if (!inherits(item, "stac_item")) {
    cli::cli_abort("'item' must be a stac_item object")
  }
  if (is.null(asset_key)) {
    cli::cli_abort(c(
      "{.arg asset_key} is required.",
      i = "{.field raster:bands} is defined on assets, not item properties."
    ))
  }
  item <- add_stac_extension(item, "raster")
  return(attach_bands(
    item,
    bands,
    asset_key = asset_key,
    field = "raster:bands",
    constructor = raster_band
  ))
}

# raster_band ----

#' Creates a band object for use with the Raster Extension. Describes the
#' characteristics of a single raster band including data type, nodata values,
#' scale/offset transforms, and statistics.
#'
#' @description
#' `raster_band()` validates and returns a plain list used as an entry in the
#' `raster:bands` array, carrying the Raster extension's fields
#'
#' @param nodata (numeric or NULL, optional) Pixel value(s) that should be
#'   interpreted as "no data". Can be a single value or vector of values. Common
#'   values: 0, -9999, NaN.
#' @param data_type (character, optional) Data type of the band. Must be one of:
#'   "int8", "int16", "int32", "int64", "uint8", "uint16", "uint32", "uint64",
#'   "float16", "float32", "float64", "cint16", "cint32", "cfloat32",
#'   "cfloat64", or "other".
#' @param unit (character, optional) Unit of measurement for the pixel values.
#'   Examples: "m" (meters), "W sr-1 m-2" (radiance), "1"
#'   (unitless/reflectance).
#' @param statistics (list, optional) Statistics object created with
#'   `raster_statistics()` describing the distribution of pixel values.
#' @param sampling single length character, must be either 'point' where the
#'   pixel value represents a point sample at the centre of the pixel, or 'area'
#'   where the pixel value should be assumed to represent a sampling over the
#'   region of the pixel
#' @param bits_per_sample (integer, optional) Actual number of bits used for
#'   this band. Only needed when different from the standard for the data type
#'   (e.g., 1-bit data stored in uint8).
#' @param spatial_resolution (numeric, optional) Average spatial resolution of
#'   pixels in the band, in meters. Useful when resolution varies or differs
#'   from ground sample distance (gsd).
#' @param scale (numeric, optional) Multiplicative scaling factor to transform
#'   pixel values: `physical_value = scale * DN + offset`. Default is 1.
#' @param offset (numeric, optional) Additive offset to transform pixel values:
#'   `physical_value = scale * DN + offset`. Default is 0.
#' @param histogram (list, optional) Histogram object created with
#'   `raster_histogram()` describing the distribution of pixel values.
#' @param ... Additional fields for the band object. Can include fields from
#'   other extensions like `"common_name"`, `"center_wavelength"`.
#' @returns A plain named list in the band's JSON form, with fields matching
#'   this function's arguments, ready to store in the `raster:bands` array.
#' @export
raster_band <- function(
  nodata = NULL,
  data_type = NULL,
  unit = NULL,
  statistics = NULL,
  sampling = NULL,
  bits_per_sample = NULL,
  spatial_resolution = NULL,
  scale = 1,
  offset = 0,
  histogram = NULL,
  ...
) {
  extra_fields <- list(...)

  if (!is.null(nodata) && !is.numeric(nodata)) {
    cli::cli_abort("{.arg nodata} must be NULL or numeric.")
  }

  rlang::check_string(data_type, arg = "data_type", allow_null = TRUE)
  if (!is.null(data_type) && nzchar(data_type)) {
    valid_types <- c(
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
    if (!data_type %in% valid_types) {
      cli::cli_warn(c(
        "'{data_type}' is not a standard data type.",
        i = "Valid types: {paste(valid_types, collapse = ', ')}"
      ))
    }
  }

  rlang::check_string(unit, arg = "unit", allow_null = TRUE)
  statistics <- as_raster_statistics(statistics)

  rlang::check_string(sampling, arg = "sampling", allow_null = TRUE, allow_empty = FALSE)
  if (!is.null(sampling) && !sampling %in% c("area", "point")) {
    cli::cli_abort("'sampling' must be either 'area' or 'point'")
  }

  rlang::check_number_whole(bits_per_sample, arg = "bits_per_sample", allow_null = TRUE, min = 1)
  if (!is.null(bits_per_sample)) bits_per_sample <- as.integer(bits_per_sample)

  rlang::check_number_decimal(spatial_resolution, arg = "spatial_resolution", allow_null = TRUE)
  if (!is.null(spatial_resolution) && spatial_resolution <= 0) {
    cli::cli_abort("'spatial_resolution' must be greater than zero")
  }

  rlang::check_number_decimal(scale, arg = "scale", allow_null = TRUE)
  rlang::check_number_decimal(offset, arg = "offset", allow_null = TRUE)
  histogram <- as_raster_histogram(histogram)

  # Return the plain JSON form: the fields use their bare names, matching
  # this function's arguments. NULL fields are dropped.
  fields <- compact_nulls(list(
    nodata = if (length(nodata) > 0) nodata else NULL,
    data_type = if (length(data_type) > 0) data_type else NULL,
    unit = if (length(unit) > 0) unit else NULL,
    statistics = if (length(statistics) > 0) statistics else NULL,
    sampling = sampling,
    bits_per_sample = bits_per_sample,
    spatial_resolution = spatial_resolution,
    scale = scale,
    offset = offset,
    histogram = if (length(histogram) > 0) histogram else NULL
  ))

  return(c(fields, extra_fields))
}

# raster_statistics ----

#' Create Raster Statistics Object
#'
#' @description
#' Creates a statistics object for describing the distribution of pixel values
#' in a raster band.
#'
#' @param minimum (numeric, optional) Minimum pixel value in the band.
#' @param maximum (numeric, optional) Maximum pixel value in the band.
#' @param mean (numeric, optional) Mean (average) pixel value in the band.
#' @param stddev (numeric, optional) Standard deviation of pixel values.
#' @param valid_percent (numeric, optional) Percentage of valid (non-nodata)
#'   pixels. Should be between 0 and 100.
#'
#' @return A plain named list in the statistics JSON form, with `NULL` fields
#'   dropped, for example `stats$minimum` and `stats$valid_percent`.
#'
#' @examples
#' stats <- raster_statistics(
#'   minimum = 0,
#'   maximum = 10000,
#'   mean = 2500,
#'   stddev = 1200,
#'   valid_percent = 99.8
#' )
#' stats$minimum
#' stats$valid_percent
#'
#' @export
raster_statistics <- function(
  minimum = NULL,
  maximum = NULL,
  mean = NULL,
  stddev = NULL,
  valid_percent = NULL
) {
  rlang::check_number_decimal(minimum, arg = "minimum", allow_null = TRUE)
  rlang::check_number_decimal(maximum, arg = "maximum", allow_null = TRUE)
  rlang::check_number_decimal(mean, arg = "mean", allow_null = TRUE)
  rlang::check_number_decimal(stddev, arg = "stddev", allow_null = TRUE)
  rlang::check_number_decimal(valid_percent, arg = "valid_percent", allow_null = TRUE)

  if (!is.null(valid_percent) && (valid_percent < 0 || valid_percent > 100)) {
    cli::cli_warn("'valid_percent' should be between 0 and 100")
  }

  return(compact_nulls(list(
    minimum = minimum,
    maximum = maximum,
    mean = mean,
    stddev = stddev,
    valid_percent = valid_percent
  )))
}

as_raster_statistics <- function(x) {
  if (is.null(x)) {
    return(NULL)
  }
  if (!is.list(x)) {
    cli::cli_abort("'statistics' must be a raster_statistics list or NULL.")
  }
  return(do.call(raster_statistics, x))
}

# raster_histogram ----

#' Create Raster Histogram Object
#'
#' @description
#' Creates a histogram object describing the distribution of pixel values in a
#' raster band. The histogram format follows the structure produced by GDAL's
#' `gdalinfo -hist -json` command.
#'
#' @param count (integer, required) Number of buckets in the histogram.
#' @param min (numeric, required) Lower bound of the histogram.
#' @param max (numeric, required) Upper bound of the histogram.
#' @param buckets (integer vector, required) Array of counts for each bucket.
#'   Length must equal `count`.
#'
#' @return A plain named list in the histogram JSON form, for example
#'   `hist$count` and `hist$buckets`.
#'
#' @examples
#' # Simple histogram with 5 buckets
#' hist <- raster_histogram(
#'   count = 5,
#'   min = 0,
#'   max = 100,
#'   buckets = c(1500, 3200, 4100, 2800, 1400)
#' )
#' hist$count
#' hist$buckets
#'
#' @export
raster_histogram <- function(
  count = cli::cli_abort("'count' is required"),
  min = cli::cli_abort("'min' is required"),
  max = cli::cli_abort("'max' is required"),
  buckets = cli::cli_abort("'buckets' is required")
) {
  rlang::check_number_whole(count, arg = "count", min = 0)
  count <- as.integer(count)
  rlang::check_number_decimal(min, arg = "min")
  rlang::check_number_decimal(max, arg = "max")

  if (
    !is.numeric(buckets) ||
      anyNA(buckets) ||
      !all(buckets == trunc(buckets))
  ) {
    cli::cli_abort("'buckets' must contain only integers")
  }
  buckets <- as.integer(buckets)

  if (min >= max) {
    cli::cli_abort("'min' must be smaller than 'max'")
  }

  if (length(buckets) != count) {
    cli::cli_abort(glue::glue(
      "'buckets' length ({length(buckets)}) must equal 'count' ({count})"
    ))
  }

  return(list(count = count, min = min, max = max, buckets = buckets))
}

as_raster_histogram <- function(x) {
  if (is.null(x)) {
    return(NULL)
  }

  if (!is.list(x)) {
    cli::cli_abort("'histogram' must be a raster_histogram list or NULL.")
  }

  return(do.call(raster_histogram, x))
}


# band_from_file ----

#' Extract Raster Band Metadata from a File
#'
#' @description
#' Extracts raster metadata from a file using `terra` and `sf::gdal_utils`.
#' Creates band objects with data type, spatial resolution, and optionally
#' statistics.
#'
#' @param file (character, required) Path to the raster file.
#' @param calculate_statistics (logical, optional) If TRUE, calculates min, max,
#'   mean, and standard deviation for each band. Default is FALSE (can be slow
#'   for large files).
#' @param sample_size (integer, optional) Number of pixels to sample per band
#'   when calculating statistics. If NULL, all pixels are used. Default is
#'   1000 pixels.
#'
#' @return A list of raster band objects, one per band in the file.
#'
#' @examples
#' \dontrun{
#' # Extract basic metadata
#' bands <- band_from_file("path/to/image.tif")
#'
#' # Extract metadata with statistics
#' bands <- band_from_file(
#'   "path/to/image.tif",
#'   calculate_statistics = TRUE
#' )
#'
#' # Add to STAC item
#' item <- item |>
#'   add_asset("data", "path/to/image.tif", type = "image/tiff") |>
#'   add_raster_extension(bands = bands, asset_key = "data")
#' }
#'
#' @export
band_from_file <- function(
  file,
  calculate_statistics = FALSE,
  sample_size = 1000L
) {
  if (!requireNamespace("terra", quietly = TRUE)) {
    cli::cli_abort(c(
      "Package 'terra' is required.",
      "i" = "Install with: install.packages('terra')"
    ))
  }

  r <- terra::rast(file)
  return(bands_from_terra(
    r,
    calculate_statistics = calculate_statistics,
    sample_size = sample_size
  ))
}
