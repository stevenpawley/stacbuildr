#' Add EO Extension to a STAC Item
#'
#' @description
#' Adds the Electro-Optical (EO) Extension to a STAC Item. EO data is
#' considered to be data that represents a snapshot of the Earth for a single date
#' and time. It could consist of multiple spectral bands in any part of the
#' electromagnetic spectrum.
#'
#' Bands are stored in the `eo:bands` field in item properties or asset
#' metadata. The EO-specific band fields use their bare names, matching the
#' arguments of [eo_band()].
#'
#' @param item A STAC Item object created with `stac_item()`.
#' @param bands (list, optional) A list of band objects created with `eo_band()`,
#'   or plain lists in the `eo:bands` JSON form (e.g. `list(name = "B1",
#'   common_name = "coastal")`). Each band describes the characteristics of
#'   a spectral band. If the asset has multiple bands, provide a list with one
#'   entry per band in order.
#' @param cloud_cover (numeric, optional) Estimate of cloud cover as a
#'   percentage (0-100). Should only include valid data regions, excluding nodata
#'   areas. If not available or cannot be calculated, should not be provided.
#' @param snow_cover (numeric, optional) Estimate of snow/ice cover as a percentage
#'   (0-100) of the entire scene. Should only include valid data regions. If not
#'   available, should not be provided.
#' @param asset_key (character, optional) If provided, adds the bands to a specific
#'   asset rather than to the item properties. The cloud_cover and snow_cover
#'   properties will always be added to item properties (not assets) as they
#'   typically apply to the entire scene.
#'
#' @details
#' ## Extension Schema URI
#' The EO Extension v1.1.0 schema URI is:
#' `https://stac-extensions.github.io/eo/v1.1.0/schema.json`
#'
#' ## Band Object Fields
#' Inside `eo:bands`, the general fields come from STAC Common Metadata and
#' the EO-specific ones use their bare names:
#' * `name`: Name of the band (e.g., "B01", "B02", "B1", "B5")
#' * `description`: Description of the band
#' * `common_name`: Common name of the band (e.g., "red", "green", "blue", "nir")
#' * `center_wavelength`: Center wavelength in micrometers.
#' * `full_width_half_max`: Full width at half maximum (FWHM) in micrometers
#' * `solar_illumination`: Solar illumination at the band's wavelength
#'
#' ## Wavelength Units
#' For example, if we were given a band described as (0.4um - 0.5um) the
#' `center_wavelength` would be 0.45um and the `full_width_half_max`
#' would be 0.1um.
#'
#' @return The modified STAC Item with EO extension fields added.
#' @references
#' EO Extension Specification:
#' \url{https://github.com/stac-extensions/eo}
#'
#' @examples
#' # Create an item
#' item <- stac_item(
#'   id = "LC08_L2SP_001002_20230615",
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
#'   datetime = "2023-06-15T10:30:00Z",
#'   properties = list(
#'     platform = "landsat-8",
#'     instruments = c("oli", "tirs")
#'   )
#' )
#'
#' # Add EO extension with cloud cover
#' item <- add_eo_extension(item, cloud_cover = 12.5)
#'
#' # Create multispectral bands
#' red_band <- eo_band(
#'   name = "B4",
#'   common_name = "red",
#'   center_wavelength = 0.665,
#'   full_width_half_max = 0.038
#' )
#'
#' green_band <- eo_band(
#'   name = "B3",
#'   common_name = "green",
#'   center_wavelength = 0.560,
#'   full_width_half_max = 0.043
#' )
#'
#' blue_band <- eo_band(
#'   name = "B2",
#'   common_name = "blue",
#'   center_wavelength = 0.490,
#'   full_width_half_max = 0.038
#' )
#'
#' nir_band <- eo_band(
#'   name = "B5",
#'   common_name = "nir",
#'   center_wavelength = 0.865,
#'   full_width_half_max = 0.033
#' )
#'
#' # Add bands to the item
#' item <- item |>
#'   add_asset(
#'     "visual",
#'     href = "https://example.com/LC08_visual.tif",
#'     type = "image/tiff; application=geotiff",
#'     roles = c("data")
#'   ) |>
#'   add_eo_extension(
#'     bands = list(red_band, green_band, blue_band, nir_band),
#'     cloud_cover = 5.2,
#'     asset_key = "visual"
#'   )
#'
#' # Combine EO and Raster extensions
#' combined_band <- eo_band(
#'   name = "B4",
#'   common_name = "red",
#'   center_wavelength = 0.665,
#'   full_width_half_max = 0.038,
#'   description = "Red band (0.64-0.67)"
#' )
#'
#' # Describe the same band with the Raster extension on the same asset
#' item <- item |>
#'   add_eo_extension(bands = list(combined_band), asset_key = "visual") |>
#'   add_raster_extension(
#'     bands = list(raster_band(
#'       nodata = 0, data_type = "uint16",
#'       spatial_resolution = 30, scale = 0.0001
#'     )),
#'     asset_key = "visual"
#'   )
#'
#' @export
add_eo_extension <- function(
  item,
  bands = NULL,
  cloud_cover = NULL,
  snow_cover = NULL,
  asset_key = NULL
) {
  # EO extension has to be added to a STAC item
  if (!inherits(item, "stac_item")) {
    cli::cli_abort("'item' must be a stac_item object")
  }

  if (!is.null(cloud_cover)) {
    if (cloud_cover < 0 || cloud_cover > 100) {
      cli::cli_abort("'cloud_cover' must be between 0 and 100")
    }
    item$properties[["eo:cloud_cover"]] <- cloud_cover
  }

  if (!is.null(snow_cover)) {
    if (snow_cover < 0 || snow_cover > 100) {
      cli::cli_abort("'snow_cover' must be between 0 and 100")
    }
    item$properties[["eo:snow_cover"]] <- snow_cover
  }

  # Add the extension
  item <- add_stac_extension(item, "eo")

  if (!is.null(bands)) {
    item <- attach_bands(item, bands, asset_key = asset_key)
  }

  return(item)
}


#' Create an EO Band Object
#'
#' @description
#' Creates a band object for use with the Electro-Optical (EO) Extension.
#' Describes the characteristics of a spectral band including wavelength
#' information and common names.
#'
#' @param name (character, optional) Name of the band as given by the data provider
#'   (e.g., "B01", "B02", "B1", "B5", "QA").
#' @param common_name (character, optional) Common name of the band. Should be
#'   one of the standard names if applicable: "coastal", "blue", "green", "red",
#'   "rededge", "rededge071", "rededge075", "rededge078", "nir", "nir08", "nir09",
#'   "cirrus", "swir16", "swir22", "lwir", "lwir11", "lwir12", "pan".
#' @param description (character, optional) Description to fully explain the band.
#'   CommonMark 0.29 syntax may be used for rich text representation.
#' @param center_wavelength (numeric, optional) Center wavelength of the band in
#'   micrometers. For example, the red band might be 0.665.
#' @param full_width_half_max (numeric, optional) Full width at half maximum
#'   (FWHM) of the band, in micrometers. This is the width of the band as
#'   measured at half the maximum transmission.
#' @param solar_illumination (numeric, optional) Solar illumination value for the
#'   band, as measured at the top of atmosphere. Used in atmospheric correction
#'   and radiometric calibration.
#' @param ... Additional fields for the band object. Can include fields from other
#'   extensions like raster fields (`nodata`, `data_type`, `spatial_resolution`,
#'   `scale`, etc.).
#'
#' @return A plain named list in the band's JSON form, ready to store in an
#'   item or asset. The EO-specific fields keep their bare names, matching
#'   the arguments of this function; `name` and `description` also come from
#'   STAC Common Metadata.
#'
#' @details
#' ## Common Names
#' The use of `common_name` is recommended when the band corresponds to a standard
#' spectral region. This enables interoperability across different sensors and
#' platforms. For custom or non-standard bands, use the `name` field with a
#' descriptive `description`.
#'
#' ## Wavelength Specification
#' Wavelengths should be specified in micrometers. For example:
#' * Blue: ~0.49 (490 nm)
#' * Green: ~0.56 (560 nm)
#' * Red: ~0.66 (660 nm)
#' * NIR: ~0.86 (860 nm)
#'
#' ## Combining with Raster Extension
#' The Raster extension describes the same bands in its own `raster:bands`
#' array. A band object may hold raster metadata too, added via `...`: raster
#' fields use bare names — `nodata`, `data_type`, `scale`, `offset` and
#' `spatial_resolution` are the common ones.
#'
#' @examples
#' # Simple band with common name
#' band <- eo_band(
#'   name = "B4",
#'   common_name = "red"
#' )
#'
#' # Band with full wavelength specification
#' band <- eo_band(
#'   name = "B8",
#'   common_name = "nir",
#'   center_wavelength = 0.865,
#'   full_width_half_max = 0.033,
#'   description = "Near Infrared band (0.85-0.88)"
#' )
#'
#' # Band with solar illumination
#' band <- eo_band(
#'   name = "B2",
#'   common_name = "blue",
#'   center_wavelength = 0.490,
#'   full_width_half_max = 0.065,
#'   solar_illumination = 1959.66
#' )
#'
#' # Combine with raster metadata
#' band <- eo_band(
#'   name = "B4",
#'   common_name = "red",
#'   center_wavelength = 0.665,
#'   full_width_half_max = 0.038,
#'   nodata = 0,
#'   data_type = "uint16",
#'   spatial_resolution = 30,
#'   scale = 0.0001,
#'   offset = 0
#' )
#'
#' @export
eo_band <- function(
  name = NULL,
  common_name = NULL,
  description = NULL,
  center_wavelength = NULL,
  full_width_half_max = NULL,
  solar_illumination = NULL,
  ...
) {
  extra_fields <- list(...)

  if (!is.null(common_name)) {
    valid_common_names <- c(
      "coastal",
      "blue",
      "green",
      "red",
      "rededge",
      "rededge071",
      "rededge075",
      "rededge078",
      "nir",
      "nir08",
      "nir09",
      "cirrus",
      "swir16",
      "swir22",
      "lwir",
      "lwir11",
      "lwir12",
      "pan"
    )

    if (!common_name %in% valid_common_names) {
      cli::cli_warn(c(
        "'{common_name}' is not a standard common_name.",
        i = "Standard names: {paste(valid_common_names, collapse = ', ')}"
      ))
    }
  }

  rlang::check_string(name, arg = "name", allow_null = TRUE)
  rlang::check_string(common_name, arg = "common_name", allow_null = TRUE)
  rlang::check_string(description, arg = "description", allow_null = TRUE)
  rlang::check_number_decimal(center_wavelength, arg = "center_wavelength", allow_null = TRUE)
  rlang::check_number_decimal(full_width_half_max, arg = "full_width_half_max", allow_null = TRUE)
  rlang::check_number_decimal(solar_illumination, arg = "solar_illumination", allow_null = TRUE)

  # Return the plain JSON form: the fields use their bare names, matching
  # this function's arguments. NULL fields are dropped.
  fields <- compact_nulls(list(
    name = name,
    description = description,
    common_name = common_name,
    center_wavelength = center_wavelength,
    full_width_half_max = full_width_half_max,
    solar_illumination = solar_illumination
  ))

  return(c(fields, extra_fields))
}


#' Create Standard Landsat 8/9 OLI Bands
#'
#' @description
#' Helper function to create standard band definitions for Landsat 8 and 9
#' Operational Land Imager (OLI) sensors.
#'
#' @param include_thermal (logical, optional) If TRUE, includes TIRS thermal
#'   bands (B10, B11). Default is FALSE (OLI bands only).
#'
#' @return A list of EO band objects representing Landsat OLI/TIRS bands.
#'
#' @examples
#' bands <- landsat_oli_bands()
#'
#' item <- stac_item(
#'   id = "LC09_L2SP_001002_20230615",
#'   geometry = list(
#'     type = "Polygon",
#'     coordinates = list(list(
#'       c(-105.5, 39.5), c(-104.5, 39.5), c(-104.5, 40.5),
#'       c(-105.5, 40.5), c(-105.5, 39.5)
#'     ))
#'   ),
#'   bbox = c(-105.5, 39.5, -104.5, 40.5),
#'   datetime = "2023-06-15T10:30:00Z",
#'   properties = list()
#' )
#'
#' item <- item |>
#'   add_eo_extension(bands = bands)
#'
#' @export
landsat_oli_bands <- function(include_thermal = FALSE) {
  bands <- list(
    eo_band(
      name = "B1",
      common_name = "coastal",
      center_wavelength = 0.44,
      full_width_half_max = 0.02
    ),
    eo_band(
      name = "B2",
      common_name = "blue",
      center_wavelength = 0.48,
      full_width_half_max = 0.06
    ),
    eo_band(
      name = "B3",
      common_name = "green",
      center_wavelength = 0.56,
      full_width_half_max = 0.06
    ),
    eo_band(
      name = "B4",
      common_name = "red",
      center_wavelength = 0.655,
      full_width_half_max = 0.04
    ),
    eo_band(
      name = "B5",
      common_name = "nir",
      center_wavelength = 0.865,
      full_width_half_max = 0.03
    ),
    eo_band(
      name = "B6",
      common_name = "swir16",
      center_wavelength = 1.61,
      full_width_half_max = 0.08
    ),
    eo_band(
      name = "B7",
      common_name = "swir22",
      center_wavelength = 2.2,
      full_width_half_max = 0.18
    ),
    eo_band(
      name = "B8",
      common_name = "pan",
      center_wavelength = 0.59,
      full_width_half_max = 0.18
    ),
    eo_band(
      name = "B9",
      common_name = "cirrus",
      center_wavelength = 1.37,
      full_width_half_max = 0.02
    )
  )

  if (include_thermal) {
    bands <- c(
      bands,
      list(
        eo_band(
          name = "B10",
          common_name = "lwir11",
          center_wavelength = 10.895,
          full_width_half_max = 0.59
        ),
        eo_band(
          name = "B11",
          common_name = "lwir12",
          center_wavelength = 12.005,
          full_width_half_max = 1.01
        )
      )
    )
  }

  return(bands)
}


#' Create Standard Sentinel-2 MSI Bands
#'
#' @description
#' Helper function to create standard band definitions for Sentinel-2
#' MultiSpectral Instrument (MSI) sensors.
#'
#' @return A list of EO band objects representing Sentinel-2 MSI bands.
#'
#' @examples
#' bands <- sentinel2_msi_bands()
#'
#' item <- stac_item(
#'   id = "S2A_MSIL2A_20230615T101021",
#'   geometry = list(
#'     type = "Polygon",
#'     coordinates = list(list(
#'       c(-105.5, 39.5), c(-104.5, 39.5), c(-104.5, 40.5),
#'       c(-105.5, 40.5), c(-105.5, 39.5)
#'     ))
#'   ),
#'   bbox = c(-105.5, 39.5, -104.5, 40.5),
#'   datetime = "2023-06-15T10:30:00Z",
#'   properties = list()
#' )
#'
#' item <- item |>
#'   add_eo_extension(bands = bands)
#'
#' @export
sentinel2_msi_bands <- function() {
  return(list(
    eo_band(
      name = "B01",
      common_name = "coastal",
      center_wavelength = 0.443,
      full_width_half_max = 0.02
    ),
    eo_band(
      name = "B02",
      common_name = "blue",
      center_wavelength = 0.493,
      full_width_half_max = 0.065
    ),
    eo_band(
      name = "B03",
      common_name = "green",
      center_wavelength = 0.559,
      full_width_half_max = 0.035
    ),
    eo_band(
      name = "B04",
      common_name = "red",
      center_wavelength = 0.665,
      full_width_half_max = 0.031
    ),
    eo_band(
      name = "B05",
      common_name = "rededge071",
      center_wavelength = 0.704,
      full_width_half_max = 0.015
    ),
    eo_band(
      name = "B06",
      common_name = "rededge075",
      center_wavelength = 0.740,
      full_width_half_max = 0.014
    ),
    eo_band(
      name = "B07",
      common_name = "rededge078",
      center_wavelength = 0.781,
      full_width_half_max = 0.019
    ),
    eo_band(
      name = "B08",
      common_name = "nir",
      center_wavelength = 0.833,
      full_width_half_max = 0.105
    ),
    eo_band(
      name = "B8A",
      common_name = "nir08",
      center_wavelength = 0.864,
      full_width_half_max = 0.021
    ),
    eo_band(
      name = "B09",
      common_name = "nir09",
      center_wavelength = 0.944,
      full_width_half_max = 0.020
    ),
    eo_band(
      name = "B10",
      common_name = "cirrus",
      center_wavelength = 1.375,
      full_width_half_max = 0.029
    ),
    eo_band(
      name = "B11",
      common_name = "swir16",
      center_wavelength = 1.612,
      full_width_half_max = 0.092
    ),
    eo_band(
      name = "B12",
      common_name = "swir22",
      center_wavelength = 2.194,
      full_width_half_max = 0.179
    )
  ))
}

#' Create Standard WorldView-3 Bands
#'
#' @description
#' Helper function to create standard band definitions for WorldView-3
#' sensors.
#'
#' @return A list of EO band objects representing WorldView-3 bands.
#'
#' @examples
#' bands <- worldview3_bands()
#' @export
worldview3_bands <- function() {
  return(list(
    eo_band(
      name = "PAN",
      common_name = "pan",
      center_wavelength = 0.625,
      full_width_half_max = 0.350
    ),
    eo_band(
      name = "B01",
      common_name = "coastal",
      center_wavelength = 0.425,
      full_width_half_max = 0.050
    ),
    eo_band(
      name = "B02",
      common_name = "blue",
      center_wavelength = 0.480,
      full_width_half_max = 0.060
    ),
    eo_band(
      name = "B03",
      common_name = "green",
      center_wavelength = 0.545,
      full_width_half_max = 0.070
    ),
    eo_band(
      name = "B04",
      common_name = "yellow",
      center_wavelength = 0.605,
      full_width_half_max = 0.040
    ),
    eo_band(
      name = "B05",
      common_name = "red",
      center_wavelength = 0.660,
      full_width_half_max = 0.060
    ),
    eo_band(
      name = "B06",
      common_name = "rededge",
      center_wavelength = 0.725,
      full_width_half_max = 0.040
    ),
    eo_band(
      name = "B07",
      common_name = "nir01",
      center_wavelength = 0.833,
      full_width_half_max = 0.125
    ),
    eo_band(
      name = "B08",
      common_name = "nir02",
      center_wavelength = 0.950,
      full_width_half_max = 0.180
    ),
    eo_band(
      name = "B09",
      common_name = "swir01",
      center_wavelength = 1.210,
      full_width_half_max = 0.030
    ),
    eo_band(
      name = "B10",
      common_name = "swir02",
      center_wavelength = 1.570,
      full_width_half_max = 0.040
    ),
    eo_band(
      name = "B11",
      common_name = "swir03",
      center_wavelength = 1.660,
      full_width_half_max = 0.040
    ),
    eo_band(
      name = "B12",
      common_name = "swir04",
      center_wavelength = 1.730,
      full_width_half_max = 0.040
    ),
    eo_band(
      name = "B13",
      common_name = "swir05",
      center_wavelength = 2.165,
      full_width_half_max = 0.040
    ),
    eo_band(
      name = "B14",
      common_name = "swir06",
      center_wavelength = 2.205,
      full_width_half_max = 0.040
    ),
    eo_band(
      name = "B15",
      common_name = "swir07",
      center_wavelength = 2.260,
      full_width_half_max = 0.050
    ),
    eo_band(
      name = "B16",
      common_name = "swir08",
      center_wavelength = 2.330,
      full_width_half_max = 0.070
    )
  ))
}

#' Create Standard Planet SkySat Bands
#'
#' @description
#' Helper function to create standard band definitions for Planet SkySat
#' sensors.
#'
#' @return A list of EO band objects representing Planet SkySat bands.
#'
#' @examples
#' bands <- skysat_bands()
#' @export
skysat_bands <- function() {
  return(list(
    eo_band(
      name = "B01",
      common_name = "blue",
      center_wavelength = 0.4825,
      full_width_half_max = 0.065
    ),
    eo_band(
      name = "B02",
      common_name = "green",
      center_wavelength = 0.555,
      full_width_half_max = 0.08
    ),
    eo_band(
      name = "B03",
      common_name = "red",
      center_wavelength = 0.65,
      full_width_half_max = 0.09
    ),
    eo_band(
      name = "B04",
      common_name = "nir",
      center_wavelength = 0.77,
      full_width_half_max = 0.06
    ),
    eo_band(
      name = "PAN",
      common_name = "pan",
      center_wavelength = 0.675,
      full_width_half_max = 0.45
    )
  ))
}


#' Create Standard PlanetScope Bands
#'
#' @description
#' Helper function to create standard band definitions for PlanetScope
#' sensors (Dove Classic, Dove-R, SuperDove).
#'
#' @return A list of EO band objects representing PlanetScope bands.
#'
#' @examples
#' bands <- planetscope_bands()
#' @export
planetscope_bands <- function() {
  return(list(
    eo_band(
      name = "B01",
      common_name = "coastal",
      center_wavelength = 0.443,
      full_width_half_max = 0.02
    ),
    eo_band(
      name = "B02",
      common_name = "blue",
      center_wavelength = 0.49,
      full_width_half_max = 0.05
    ),
    eo_band(
      name = "B03",
      common_name = "green1",
      center_wavelength = 0.531,
      full_width_half_max = 0.036
    ),
    eo_band(
      name = "B04",
      common_name = "green",
      center_wavelength = 0.565,
      full_width_half_max = 0.036
    ),
    eo_band(
      name = "B05",
      common_name = "yellow",
      center_wavelength = 0.61,
      full_width_half_max = 0.02
    ),
    eo_band(
      name = "B06",
      common_name = "red",
      center_wavelength = 0.665,
      full_width_half_max = 0.031
    ),
    eo_band(
      name = "B07",
      common_name = "rededge",
      center_wavelength = 0.705,
      full_width_half_max = 0.015
    ),
    eo_band(
      name = "B08",
      common_name = "nir",
      center_wavelength = 0.865,
      full_width_half_max = 0.04
    )
  ))
}


# Band array validation -----------------------------------------------------
#
# Each band-level extension carries its own array (`eo:bands`, `raster:bands`),
# whose entries are validated against that extension's constructor. Bands are
# stored as plain lists, so an `eo:bands` entry that also carries raster
# fields round-trips without reconstruction.
#
# @keywords internal
validate_bands <- function(bands, arg = "bands", constructor = eo_band) {
  if (inherits(bands, "stac_object")) {
    cli::cli_abort(c(
      "'{arg}' must be a list of band objects.",
      i = "Pass bands = list(band_from_file(...)), not bands = band_from_file(...)."
    ))
  }
  if (!is.list(bands)) {
    cli::cli_abort("'{arg}' must be a list of band objects or lists.")
  }

  for (i in seq_along(bands)) {
    entry <- bands[[i]]
    if (!is.list(entry)) {
      cli::cli_abort("'{arg}[[{i}]]' is not a valid band object.")
    }
    tryCatch(
      validate_extension_subobject(entry, constructor, deparse(substitute(constructor))),
      error = function(e) {
        cli::cli_abort(c(
          "'{arg}[[{i}]]' is not a valid STAC band object.",
          x = conditionMessage(e)
        ))
      }
    )
  }

  return(stac_to_nested_list(bands))
}
