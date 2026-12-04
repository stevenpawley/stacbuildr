# Add EO Extension to a STAC Item

Adds the Electro-Optical (EO) Extension to a STAC Item. EO data is
considered to be data that represents a snapshot of the Earth for a
single date and time. It could consist of multiple spectral bands in any
part of the electromagnetic spectrum.

Bands are stored in the `eo:bands` field on assets. Item properties can
also include `eo:bands` as a summary, but only if at least one asset
already has a valid `eo:bands` array. Prefer the asset's bands when
interpreting an asset. The EO-specific band fields use their bare names,
matching the arguments of
[`eo_band()`](https://stevenpawley.github.io/stacbuildr/reference/eo_band.md).

## Usage

``` r
add_eo_extension(
  item,
  bands = NULL,
  cloud_cover = NULL,
  snow_cover = NULL,
  asset_key = NULL
)
```

## Arguments

- item:

  A STAC Item object created with
  [`stac_item()`](https://stevenpawley.github.io/stacbuildr/reference/stac_item.md).

- bands:

  (list, optional) A non-empty list of band objects created with
  [`eo_band()`](https://stevenpawley.github.io/stacbuildr/reference/eo_band.md),
  or plain lists in the `eo:bands` JSON form (e.g.
  `list(name = "B1", common_name = "coastal")`). Each band must contain
  at least one field. For a multiband asset, list its bands in order.

- cloud_cover:

  (numeric, optional) Estimate of cloud cover as a percentage (0-100).
  Should only include valid data regions, excluding nodata areas. If not
  available or cannot be calculated, should not be provided.

- snow_cover:

  (numeric, optional) Estimate of snow/ice cover as a percentage (0-100)
  of the entire scene. Should only include valid data regions. If not
  available, should not be provided.

- asset_key:

  (character, optional) If provided, adds the bands to a specific asset
  rather than to the item properties. The cloud_cover and snow_cover
  properties will always be added to item properties (not assets) as
  they typically apply to the entire scene.

## Value

The modified STAC Item with EO extension fields added.

## Details

### Extension Schema URI

The EO Extension v1.1.0 schema URI is:
`https://stac-extensions.github.io/eo/v1.1.0/schema.json`

### Band Object Fields

Inside `eo:bands`, the general fields come from STAC Common Metadata and
the EO-specific ones use their bare names:

- `name`: Name of the band (e.g., "B01", "B02", "B1", "B5")

- `description`: Description of the band

- `common_name`: Common name of the band (e.g., "red", "green", "blue",
  "nir")

- `center_wavelength`: Center wavelength in micrometers.

- `full_width_half_max`: Full width at half maximum (FWHM) in
  micrometers

- `solar_illumination`: Solar illumination at the band's wavelength

### Wavelength Units

For example, if we were given a band described as (0.4um - 0.5um) the
`center_wavelength` would be 0.45um and the `full_width_half_max` would
be 0.1um.

### Version 1.1 vs 2.0

This package targets EO v1.1.0. In EO 2.0.0, `eo:bands` was removed in
favor of the common `bands` array from STAC common metadata, and the
extension-specific fields are prefixed: `common_name` -\>
`eo:common_name`, `center_wavelength` -\> `eo:center_wavelength`,
`full_width_half_max` -\> `eo:full_width_half_max`, `solar_illumination`
-\> `eo:solar_illumination`. `name` and `description` remain unprefixed,
becoming common metadata fields.

## References

EO Extension Specification: <https://github.com/stac-extensions/eo>

## Examples

``` r
# Create an item
item <- stac_item(
  id = "LC08_L2SP_001002_20230615",
  geometry = list(
    type = "Polygon",
    coordinates = list(list(
      c(-105.5, 39.5),
      c(-104.5, 39.5),
      c(-104.5, 40.5),
      c(-105.5, 40.5),
      c(-105.5, 39.5)
    ))
  ),
  bbox = c(-105.5, 39.5, -104.5, 40.5),
  datetime = "2023-06-15T10:30:00Z",
  properties = list(
    platform = "landsat-8",
    instruments = c("oli", "tirs")
  )
)

# Add EO extension with cloud cover
item <- add_eo_extension(item, cloud_cover = 12.5)

# Create multispectral bands
red_band <- eo_band(
  name = "B4",
  common_name = "red",
  center_wavelength = 0.665,
  full_width_half_max = 0.038
)

green_band <- eo_band(
  name = "B3",
  common_name = "green",
  center_wavelength = 0.560,
  full_width_half_max = 0.043
)

blue_band <- eo_band(
  name = "B2",
  common_name = "blue",
  center_wavelength = 0.490,
  full_width_half_max = 0.038
)

nir_band <- eo_band(
  name = "B5",
  common_name = "nir",
  center_wavelength = 0.865,
  full_width_half_max = 0.033
)

# Add bands to the asset, then optionally summarize them on the item
item <- item |>
  add_asset(
    "visual",
    href = "https://example.com/LC08_visual.tif",
    type = "image/tiff; application=geotiff",
    roles = c("data")
  ) |>
  add_eo_extension(
    bands = list(red_band, green_band, blue_band, nir_band),
    cloud_cover = 5.2,
    asset_key = "visual"
  ) |>
  add_eo_extension(bands = list(red_band, green_band, blue_band, nir_band))

# Combine EO and Raster extensions
combined_band <- eo_band(
  name = "B4",
  common_name = "red",
  center_wavelength = 0.665,
  full_width_half_max = 0.038,
  description = "Red band (0.64-0.67)"
)

# Describe the same band with the Raster extension on the same asset
item <- item |>
  add_eo_extension(bands = list(combined_band), asset_key = "visual") |>
  add_raster_extension(
    bands = list(raster_band(
      nodata = 0, data_type = "uint16",
      spatial_resolution = 30, scale = 0.0001
    )),
    asset_key = "visual"
  )
```
