# Create an EO Band Object

Creates a band object for use with the Electro-Optical (EO) Extension.
Describes the characteristics of a spectral band including wavelength
information and common names. At least one field must be supplied.

## Usage

``` r
eo_band(
  name = NULL,
  common_name = NULL,
  description = NULL,
  center_wavelength = NULL,
  full_width_half_max = NULL,
  solar_illumination = NULL,
  ...
)
```

## Arguments

- name:

  (character, optional) Name of the band as given by the data provider
  (e.g., "B01", "B02", "B1", "B5", "QA").

- common_name:

  (character, optional) Common name of the band. If supplied, must be
  one of the EO v1.1 names: "coastal", "blue", "green", "red",
  "rededge", "yellow", "pan", "nir", "nir08", "nir09", "cirrus",
  "swir16", "swir22", "lwir", "lwir11", "lwir12".

- description:

  (character, optional) Description to fully explain the band.
  CommonMark 0.29 syntax may be used for rich text representation.

- center_wavelength:

  (numeric, optional) Center wavelength of the band in micrometers. For
  example, the red band might be 0.665.

- full_width_half_max:

  (numeric, optional) Full width at half maximum (FWHM) of the band, in
  micrometers. This is the width of the band as measured at half the
  maximum transmission.

- solar_illumination:

  (numeric, optional) Solar illumination value for the band, as measured
  at the top of atmosphere. Used in atmospheric correction and
  radiometric calibration.

- ...:

  Additional fields for the band object. Can include fields from other
  extensions like raster fields (`nodata`, `data_type`,
  `spatial_resolution`, `scale`, etc.).

## Value

A plain named list in the band's JSON form, ready to store in an item or
asset. The EO-specific fields keep their bare names, matching the
arguments of this function; `name` and `description` also come from STAC
Common Metadata.

## Details

### Common Names

The use of `common_name` is recommended when the band corresponds to a
standard spectral region. This enables interoperability across different
sensors and platforms. For custom or non-standard bands, use the `name`
field with a descriptive `description`.

### Wavelength Specification

Wavelengths should be specified in micrometers. For example:

- Blue: ~0.49 (490 nm)

- Green: ~0.56 (560 nm)

- Red: ~0.66 (660 nm)

- NIR: ~0.86 (860 nm)

### Combining with Raster Extension

The Raster extension describes the same bands in its own `raster:bands`
array. A band object may hold raster metadata too, added via `...`:
raster fields use bare names — `nodata`, `data_type`, `scale`, `offset`
and `spatial_resolution` are the common ones.

### Version 1.1 vs 2.0

This function writes the EO v1.1.0 form: bare EO-specific field names
inside `eo:bands`. In EO 2.0.0 the band objects live in the common
`bands` array and the EO-specific fields are prefixed (e.g.
`eo:common_name`); `name` and `description` remain unprefixed.

## Examples

``` r
# Simple band with common name
band <- eo_band(
  name = "B4",
  common_name = "red"
)

# Band with full wavelength specification
band <- eo_band(
  name = "B8",
  common_name = "nir",
  center_wavelength = 0.865,
  full_width_half_max = 0.033,
  description = "Near Infrared band (0.85-0.88)"
)

# Band with solar illumination
band <- eo_band(
  name = "B2",
  common_name = "blue",
  center_wavelength = 0.490,
  full_width_half_max = 0.065,
  solar_illumination = 1959.66
)

# Combine with raster metadata
band <- eo_band(
  name = "B4",
  common_name = "red",
  center_wavelength = 0.665,
  full_width_half_max = 0.038,
  nodata = 0,
  data_type = "uint16",
  spatial_resolution = 30,
  scale = 0.0001,
  offset = 0
)
```
