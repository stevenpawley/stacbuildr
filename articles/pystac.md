# Comparison with PySTAC

``` r

library(stacbuildr)
library(reticulate)

py_require(c("pystac", "tzdata"))
pystac <- import("pystac")
#> Downloading uv...Done!
dt <- import("datetime")
```

This vignette compares stacbuildr with the Python
[PySTAC](https://pystac.readthedocs.io/) library by writing equivalent
catalog structures to disk and comparing the resulting JSON.

## Building a catalog with an item

### stacbuildr

``` r

catalog <- stac_catalog(
  id = "environmental-data",
  description = "A collection of environmental data",
  title = "Environmental Data Catalog"
)

item <- stac_item(
  id = "temperature",
  geometry = list(
    type = "Point",
    coordinates = c(-122.45, 54.34)
  ),
  bbox = c(-125, 50, -120, 55),
  datetime = "2023-07-06T08:00:00Z"
)

catalog <- catalog |>
  add_item(item)

print(catalog, expand = TRUE)
#> <STAC Catalog>
#>   id           : environmental-data
#>   title        : Environmental Data Catalog
#>   stac_version : 1.1.0
#>   description  : A collection of environmental data
#>   ▾ links      : 1
#>       └─ item       ./temperature/temperature.json
#>     children   : 0
#>   ▾ items      : 1
#>       └─ temperature 2023-07-06T08:00:00Z
```

### PySTAC

``` r

catalog_py <- pystac$Catalog(
  id = "environmental-data",
  description = "A collection of environmental data",
  title = "Environmental Data Catalog",
  catalog_type = pystac$CatalogType$SELF_CONTAINED
)

item_py <- pystac$Item(
  id = "temperature",
  geometry = reticulate::dict(
    type = "Point",
    coordinates = list(c(-122.45, 54.34))
  ),
  bbox = list(-125, 50, -120, 55),
  datetime = dt$datetime$fromisoformat("2023-07-06T08:00:00+00:00"),
  properties = reticulate::dict()
)

catalog_py$add_item(item_py)
#> <Link rel=item target=<Item id=temperature>>
```

## Writing to disk and comparing

Both libraries are asked to write a self-contained catalog. stacbuildr’s
`catalog_type` values line up one-to-one with PySTAC’s `CatalogType`,
and both follow [Use of
links](https://github.com/radiantearth/stac-spec/blob/master/best-practices.md#use-of-links)
in the STAC best-practices document:

| stacbuildr | PySTAC | STAC best practices |
|----|----|----|
| `"self-contained"` | `SELF_CONTAINED` | [Self-contained Catalogs](https://github.com/radiantearth/stac-spec/blob/master/best-practices.md#self-contained-catalogs) |
| `"relative"` | `RELATIVE_PUBLISHED` | [Relative Published Catalog](https://github.com/radiantearth/stac-spec/blob/master/best-practices.md#relative-published-catalog) |
| `"absolute"` | `ABSOLUTE_PUBLISHED` | [Absolute Published Catalog](https://github.com/radiantearth/stac-spec/blob/master/best-practices.md#absolute-published-catalog) |

We use the self-contained type here because these catalogs are written
to a temporary directory rather than published anywhere. The other two
types record a published location — stacbuildr takes it as `base_url`,
while PySTAC derives it from the href passed to `normalize_hrefs()` — so
they would not produce comparable output for a catalog that has no
online home.

``` r

r_path <- file.path(tempdir(), "r-stac")
write_stac(catalog, r_path, catalog_type = "self-contained", overwrite = TRUE)
#> ✔ STAC catalog written to /tmp/RtmpG8R1s5/r-stac
catalog_rjson <- jsonlite::read_json(file.path(r_path, "catalog.json"))

py_path <- file.path(tempdir(), "py-stac")
catalog_py$normalize_hrefs(py_path)
catalog_py$save(dest_href = py_path)
catalog_pyjson <- jsonlite::read_json(file.path(py_path, "catalog.json"))
```

### Catalog JSON

``` r

cat("R json output: \n")
#> R json output:
jsonlite::toJSON(catalog_rjson, pretty = TRUE, auto_unbox = TRUE)
#> {
#>   "type": "Catalog",
#>   "stac_version": "1.1.0",
#>   "id": "environmental-data",
#>   "description": "A collection of environmental data",
#>   "links": [
#>     {
#>       "rel": "root",
#>       "href": "./catalog.json",
#>       "type": "application/json",
#>       "title": "Environmental Data Catalog"
#>     },
#>     {
#>       "rel": "item",
#>       "href": "./temperature/temperature.json",
#>       "type": "application/geo+json"
#>     }
#>   ],
#>   "title": "Environmental Data Catalog"
#> }
```

``` r

cat("\nPython json output: \n")
#> 
#> Python json output:
jsonlite::toJSON(catalog_pyjson, pretty = TRUE, auto_unbox = TRUE)
#> {
#>   "type": "Catalog",
#>   "id": "environmental-data",
#>   "stac_version": "1.1.0",
#>   "description": "A collection of environmental data",
#>   "links": [
#>     {
#>       "rel": "root",
#>       "href": "./catalog.json",
#>       "type": "application/json",
#>       "title": "Environmental Data Catalog"
#>     },
#>     {
#>       "rel": "item",
#>       "href": "./temperature/temperature.json",
#>       "type": "application/geo+json"
#>     }
#>   ],
#>   "title": "Environmental Data Catalog"
#> }
```

### Item JSON

``` r

r_item <- jsonlite::read_json(file.path(r_path, "temperature", "temperature.json"))
py_item <- jsonlite::read_json(file.path(py_path, "temperature", "temperature.json"))

cat("R json output: \n")
#> R json output:
jsonlite::toJSON(r_item, pretty = TRUE, auto_unbox = TRUE)
#> {
#>   "type": "Feature",
#>   "stac_version": "1.1.0",
#>   "id": "temperature",
#>   "geometry": {
#>     "type": "Point",
#>     "coordinates": [
#>       -122.45,
#>       54.34
#>     ]
#>   },
#>   "properties": {
#>     "datetime": "2023-07-06T08:00:00Z"
#>   },
#>   "links": [
#>     {
#>       "rel": "parent",
#>       "href": "../catalog.json",
#>       "type": "application/json",
#>       "title": "Environmental Data Catalog"
#>     },
#>     {
#>       "rel": "root",
#>       "href": "../catalog.json",
#>       "type": "application/json",
#>       "title": "Environmental Data Catalog"
#>     }
#>   ],
#>   "assets": {},
#>   "bbox": [
#>     -125,
#>     50,
#>     -120,
#>     55
#>   ]
#> }
```

``` r

cat("Pystac json output: \n")
#> Pystac json output:
jsonlite::toJSON(py_item, pretty = TRUE, auto_unbox = TRUE)
#> {
#>   "type": "Feature",
#>   "stac_version": "1.1.0",
#>   "stac_extensions": [],
#>   "id": "temperature",
#>   "geometry": {
#>     "type": "Point",
#>     "coordinates": [
#>       [
#>         -122.45,
#>         54.34
#>       ]
#>     ]
#>   },
#>   "bbox": [
#>     -125,
#>     50,
#>     -120,
#>     55
#>   ],
#>   "properties": {
#>     "datetime": "2023-07-06T08:00:00Z"
#>   },
#>   "links": [
#>     {
#>       "rel": "root",
#>       "href": "../catalog.json",
#>       "type": "application/json",
#>       "title": "Environmental Data Catalog"
#>     },
#>     {
#>       "rel": "parent",
#>       "href": "../catalog.json",
#>       "type": "application/json",
#>       "title": "Environmental Data Catalog"
#>     }
#>   ],
#>   "assets": {}
#> }
```

## Assets

The item assets are functionally equivalent, with the same fields and
values.

``` r

catalog <- stac_catalog(
  id = "environmental-data",
  description = "A collection of environmental data",
  title = "Environmental Data Catalog"
)

item <- stac_item(
  id = "temperature",
  geometry = list(
    type = "Point",
    coordinates = c(-122.45, 54.34)
  ),
  bbox = c(-125, 50, -120, 55),
  datetime = "2023-07-06T08:00:00Z"
)

asset <- stac_asset(
  href = "https://example.com/temperature.tif",
  title = "Temperature GeoTIFF",
  description = "A GeoTIFF file containing temperature data.",
  type = "image/tiff; application=geotiff"
)

item <- item |>
  add_asset("temperature", asset)

catalog <- catalog |>
  add_item(item)
```

``` r

asset_py <- pystac$Asset(
  href = "https://example.com/temperature.tif",
  title = "Temperature GeoTIFF",
  description = "A GeoTIFF file containing temperature data.",
  media_type = "image/tiff; application=geotiff"
)

item_py$add_asset("temperature", asset_py)
```

Write the catalogs to disk again to include the asset and read the item
JSON:

``` r

write_stac(catalog, r_path, catalog_type = "self-contained", overwrite = TRUE)
#> ✔ STAC catalog written to /tmp/RtmpG8R1s5/r-stac
catalog_rjson <- jsonlite::read_json(file.path(r_path, "catalog.json"))

catalog_py$normalize_hrefs(py_path)
catalog_py$save(dest_href = py_path)
catalog_pyjson <- jsonlite::read_json(file.path(py_path, "catalog.json"))
```

Compare the asset in the resulting item JSON:

``` r

r_item <- jsonlite::read_json(file.path(r_path, "temperature", "temperature.json"))
py_item <- jsonlite::read_json(file.path(py_path, "temperature", "temperature.json"))

cat("R json output: \n")
#> R json output:
jsonlite::toJSON(r_item, pretty = TRUE, auto_unbox = TRUE)
#> {
#>   "type": "Feature",
#>   "stac_version": "1.1.0",
#>   "id": "temperature",
#>   "geometry": {
#>     "type": "Point",
#>     "coordinates": [
#>       -122.45,
#>       54.34
#>     ]
#>   },
#>   "properties": {
#>     "datetime": "2023-07-06T08:00:00Z"
#>   },
#>   "links": [
#>     {
#>       "rel": "parent",
#>       "href": "../catalog.json",
#>       "type": "application/json",
#>       "title": "Environmental Data Catalog"
#>     },
#>     {
#>       "rel": "root",
#>       "href": "../catalog.json",
#>       "type": "application/json",
#>       "title": "Environmental Data Catalog"
#>     }
#>   ],
#>   "assets": {
#>     "temperature": {
#>       "href": "https://example.com/temperature.tif",
#>       "title": "Temperature GeoTIFF",
#>       "description": "A GeoTIFF file containing temperature data.",
#>       "type": "image/tiff; application=geotiff"
#>     }
#>   },
#>   "bbox": [
#>     -125,
#>     50,
#>     -120,
#>     55
#>   ]
#> }
```

``` r

cat("\nPython json output: \n")
#> 
#> Python json output:
jsonlite::toJSON(py_item, pretty = TRUE, auto_unbox = TRUE)
#> {
#>   "type": "Feature",
#>   "stac_version": "1.1.0",
#>   "stac_extensions": [],
#>   "id": "temperature",
#>   "geometry": {
#>     "type": "Point",
#>     "coordinates": [
#>       [
#>         -122.45,
#>         54.34
#>       ]
#>     ]
#>   },
#>   "bbox": [
#>     -125,
#>     50,
#>     -120,
#>     55
#>   ],
#>   "properties": {
#>     "datetime": "2023-07-06T08:00:00Z"
#>   },
#>   "links": [
#>     {
#>       "rel": "root",
#>       "href": "../catalog.json",
#>       "type": "application/json",
#>       "title": "Environmental Data Catalog"
#>     },
#>     {
#>       "rel": "parent",
#>       "href": "../catalog.json",
#>       "type": "application/json",
#>       "title": "Environmental Data Catalog"
#>     }
#>   ],
#>   "assets": {
#>     "temperature": {
#>       "href": "https://example.com/temperature.tif",
#>       "type": "image/tiff; application=geotiff",
#>       "title": "Temperature GeoTIFF",
#>       "description": "A GeoTIFF file containing temperature data."
#>     }
#>   }
#> }
```
