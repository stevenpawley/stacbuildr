# Create a STAC Item from a Terra SpatRaster Object

Creates a STAC Item from a `terra` `SpatRaster` object. Automatically
extracts spatial metadata including geometry, bbox, CRS, and optionally
band information and statistics.

## Usage

``` r
item_from_terra(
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
)
```

## Arguments

- terra_obj:

  A `SpatRaster` object (from the `terra` package).

- href:

  (character, optional) URI for the main raster asset. If provided, the
  raster is added as an asset and `id` is derived from the basename when
  not explicitly set. If NULL, no asset is added, a warning is issued,
  and `id` must be supplied.

- id:

  (character, optional) Item ID. If NULL, derived from `href` basename.

- datetime:

  (character, POSIXct/POSIXlt, or Date, optional) The item datetime as
  an RFC 3339 UTC string or an R date/time object. If NULL and neither
  `start_datetime` nor `end_datetime` is given, uses current time.

- properties:

  (list, optional) Additional properties for the item.

- assets:

  (list, optional) Additional assets beyond the main raster, each a list
  with `href` and, optionally, `title`, `type`, and `roles`. The main
  raster is added as an asset only when `href` is supplied; when `href`
  is NULL, the item carries only the assets given here.

- asset_key:

  (character, optional) Key name for the main raster asset. Default is
  "data".

- asset_roles:

  (character vector, optional) Roles for the main raster asset. Default
  is c("data").

- add_raster_bands:

  (logical, optional) If TRUE, adds raster extension with band metadata.
  Default is TRUE.

- calculate_statistics:

  (logical, optional) If TRUE, calculates band statistics (min, max,
  mean, stddev). Can be slow for large rasters. Default is FALSE.

- reproject_to_wgs84:

  (logical, optional) If TRUE and raster is not in WGS84, reprojects the
  bbox geometry to WGS84 (EPSG:4326). STAC requires WGS84. Default is
  TRUE.

- start_datetime:

  (character, POSIXct/POSIXlt, or Date, optional) Start of the time
  range the item covers, for an item with no single `datetime`.

- end_datetime:

  (character, POSIXct/POSIXlt, or Date, optional) End of the time range
  the item covers, for an item with no single `datetime`.

- ...:

  Additional arguments passed to
  [`stac_item()`](https://stevenpawley.github.io/stacbuildr/reference/stac_item.md).

## Value

A STAC Item object with the raster metadata.

## Details

**STAC CRS Requirement:** STAC Items must use WGS84 (EPSG:4326) for
geometry and bbox. If your raster uses a different CRS, the geometry
will be reprojected automatically when `reproject_to_wgs84 = TRUE`.

Raster band nodata values are read from local source files when their
original band indices can be determined. Otherwise, nodata is omitted.

## Examples

``` r
if (FALSE) { # \dontrun{
library(terra)

r <- rast("path/to/image.tif")

item <- item_from_terra(
  r,
  href = "path/to/image.tif",
  datetime = "2023-06-15T10:30:00Z"
)

item <- item_from_terra(
  r,
  href = "https://example.com/image.tif",
  id = "LC08_001",
  datetime = "2023-06-15T10:30:00Z",
  properties = list(platform = "landsat-8"),
  calculate_statistics = TRUE
)
} # }
```
