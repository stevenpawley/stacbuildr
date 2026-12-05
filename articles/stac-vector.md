# Building a STAC Item from Vector Data

The
[`vignette("stac-catalog")`](https://stevenpawley.github.io/stacbuildr/articles/stac-catalog.md)
vignette starts from a raster; this one starts from vector data. It
covers:

1.  Creating an Item from an `sf` object — multiple features, a
    projected CRS, and the source file as an asset
2.  Describing the asset with the Table and Vector extensions
3.  Assembling the Item into a collection and catalog, and writing it to
    disk

## Setup

``` r

library(stacbuildr)
library(sf)
#> Linking to GEOS 3.14.1, GDAL 3.12.2, PROJ 9.7.1; sf_use_s2() is TRUE
```

## Create a synthetic wetland layer

For this example we build a small wetland layer with three features and
three attribute columns, and write it to a temporary file as GeoJSON. In
practice, replace `wetlands` with the result of
[`st_read()`](https://r-spatial.github.io/sf/reference/st_read.html) on
your own file. The layer is constructed in WGS84 and then moved to a
projected CRS, UTM 10N, which is common for local vector work.

``` r

origin <- c(-123.05, 44.05)
size <- 0.002

make_poly <- function(dx, dy) {
  coords <- c(
    origin[1] + dx,        origin[2] + dy,
    origin[1] + dx + size, origin[2] + dy,
    origin[1] + dx + size, origin[2] + dy + size,
    origin[1] + dx,        origin[2] + dy + size,
    origin[1] + dx,        origin[2] + dy
  )
  st_polygon(list(matrix(coords, nrow = 5, byrow = TRUE)))
}

wetlands <- st_sf(
  wetland_id   = c("WL-001", "WL-002", "WL-003"),
  wetland_type = c("floodplain", "seasonal", "bog"),
  geometry     = st_sfc(list(
    make_poly(0, 0),
    make_poly(0.003, 0),
    make_poly(0, 0.003)
  ))
)
st_crs(wetlands) <- 4326

wetlands <- st_transform(wetlands, 32610)
wetlands$area_ha <- st_area(wetlands) / 1e4
```

``` r

data_dir <- file.path(tempdir(), "data")
dir.create(data_dir, showWarnings = FALSE, recursive = TRUE)

geojson_path <- file.path(data_dir, "wetlands.geojson")
st_write(wetlands, geojson_path, delete_layer = TRUE)
#> Writing layer `wetlands' to data source 
#>   `/tmp/RtmpJxoImx/data/wetlands.geojson' using driver `GeoJSON'
#> Writing 3 features with 3 fields and geometry type Polygon.
```

## Create an Item from the layer

[`item_from_sf()`](https://stevenpawley.github.io/stacbuildr/reference/item_from_sf.md)
requires an `id` and a `datetime` (unlike
[`item_from_terra()`](https://stevenpawley.github.io/stacbuildr/reference/item_from_terra.md),
which derives the id from the href). Passing `href` attaches the source
file as an asset:

``` r

item <- wetlands |>
  item_from_sf(
    id = "wetlands-2024",
    datetime = "2024-05-15T00:00:00Z",
    href = geojson_path
  )

item
#> <STAC Item>
#>   id           : wetlands-2024
#>   stac_version : 1.1.0
#>   datetime     : 2024-05-15T00:00:00Z
#>   geometry     : MultiPolygon
#>   bbox         : [-123.0500, 44.0500, -123.0450, 44.0550]
#>   ▸ assets     : 1 [source]
#>     links      : 0
#>   ℹ 1 collapsed section - use print(x, expand = TRUE) to show
```

Four things happened in that one call:

- **One geometry, not three.** A STAC Item has exactly one geometry, so
  the three features are unioned:

``` r

item$geometry$type
#> [1] "MultiPolygon"
```

The union of disjoint polygons is a `MultiPolygon`; a union of adjacent
or touching polygons usually comes back as a single `Polygon`, and a
layer mixing geometry types ends up as a `GeometryCollection`.

- **Projected in, WGS84 out.** The layer is in UTM 10N, but the Item’s
  `geometry` and `bbox` are EPSG:4326, as STAC requires:

``` r

item$bbox
#>     xmin     ymin     xmax     ymax 
#> -123.050   44.050 -123.045   44.055
sf::st_crs(item)$epsg
#> [1] 4326
```

- **The asset is created for you.** `href` becomes an asset with key
  `"source"`; the media type is derived from the file extension and the
  path is normalized to an absolute one:

``` r

item$assets[["source"]]$href
#> [1] "/tmp/RtmpJxoImx/data/wetlands.geojson"
item$assets[["source"]]$type
#> [1] "application/geo+json"
```

- **The attribute columns are not absorbed.** `wetland_id`,
  `wetland_type`, and `area_ha` are not copied into the Item’s
  properties. A STAC Item describes a *dataset*; describing its tabular
  content is the job of the Table extension below.

[`geometry_from_sf()`](https://stevenpawley.github.io/stacbuildr/reference/geometry_from_sf.md)
does the geometry work and can be used on its own:

``` r

geometry_from_sf(wetlands[1, ])$type
#> [1] "Polygon"
```

## Describe the asset with the Table extension

The GeoJSON asset is a table in the literal sense: one row per feature,
a geometry column, and a few attribute columns. The [Table
extension](https://github.com/stac-extensions/table) records that schema
so a client knows what is in the file before downloading it:

``` r

item <- item |>
  add_table_extension(
    columns = list(
      table_column(name = "geometry",     description = "Wetland boundary"),
      table_column(name = "wetland_id",   description = "Feature identifier"),
      table_column(name = "wetland_type", description = "Wetland class"),
      table_column(name = "area_ha",      description = "Area in hectares")
    ),
    primary_geometry = "geometry",
    row_count = nrow(wetlands)
  )

item$properties$`table:columns`
#> [[1]]
#> [[1]]$name
#> [1] "geometry"
#> 
#> [[1]]$description
#> [1] "Wetland boundary"
#> 
#> 
#> [[2]]
#> [[2]]$name
#> [1] "wetland_id"
#> 
#> [[2]]$description
#> [1] "Feature identifier"
#> 
#> 
#> [[3]]
#> [[3]]$name
#> [1] "wetland_type"
#> 
#> [[3]]$description
#> [1] "Wetland class"
#> 
#> 
#> [[4]]
#> [[4]]$name
#> [1] "area_ha"
#> 
#> [[4]]$description
#> [1] "Area in hectares"
```

[`table_column()`](https://stevenpawley.github.io/stacbuildr/reference/table_column.md)
takes an optional `type`. If the file format has its own type system —
GeoParquet and Arrow do — use those type names, such as `"int64"`,
`"double"`, or `"binary"`. GeoJSON has no type system, so the columns
above leave it unset.

With one asset, the fields go on the item’s properties, where the
extension’s README places them. If an item bundled several tables,
`asset_key` would give each asset its own column list —
[`vignette("stac-extensions")`](https://stevenpawley.github.io/stacbuildr/articles/stac-extensions.md)
has that example.

## Describe the geometry with the Vector extension

The [Vector extension](https://github.com/stac-extensions/vector)
records the cartographic properties the table cannot: which geometry
types are present, the smallest polygon area represented (the minimum
mapping unit), and the scale at which the data was digitized. A client
reads these to decide whether the layer is fit for its purpose.

``` r

item <- item |>
  add_vector_extension(
    geometry_types = "Polygon",
    mmu = min(st_area(wetlands))[1],
    reference_scale = 10000
  )

item$properties[["vector:mmu"]]
#> [1] 35587.08
```

`mmu` is the area, in square meters, of the smallest polygon in the
dataset, so it is computed from the data rather than guessed.
`reference_scale` is the denominator of the original digitization scale
(1:10,000 here); it is the one field that can only come from knowing how
the data was made. Table and Vector are complementary — one describes
the columns, the other the geometry — and commonly appear on the same
Item.

## Assemble the collection and catalog

``` r

collection <- stac_collection(
  id = "wetlands",
  description = "Wetland polygons, 2024 field season",
  title = "Wetland Collection",
  license = "CC-BY-4.0",
  extent = extent_from_items(list(item))
)

catalog <- stac_catalog(
  id = "ecology-catalog",
  description = "Ecological datasets",
  title = "Ecology Catalog"
)

collection <- add_item(collection, item)
catalog <- add_child(catalog, collection)

print(catalog, expand = TRUE)
#> <STAC Catalog>
#>   id           : ecology-catalog
#>   title        : Ecology Catalog
#>   stac_version : 1.1.0
#>   description  : Ecological datasets
#>   ▾ links      : 1
#>       └─ child      ./wetlands/collection.json
#>   ▾ children   : 1
#>       └─ wetlands Collection Wetland Collection
```

[`extent_from_items()`](https://stevenpawley.github.io/stacbuildr/reference/extent_from_items.md)
derives the collection’s spatial extent from the item’s `bbox` and its
temporal extent from the item’s `datetime`; with a single datetime, the
interval’s end is `NULL`. How
[`add_item()`](https://stevenpawley.github.io/stacbuildr/reference/add_item.md)
and
[`add_child()`](https://stevenpawley.github.io/stacbuildr/reference/add_child.md)
retain the objects they link is covered in
[`vignette("stac-catalog")`](https://stevenpawley.github.io/stacbuildr/articles/stac-catalog.md).

## Write to disk

``` r

catalog_dir <- file.path(tempdir(), "catalog")

write_stac(
  catalog,
  catalog_dir,
  catalog_type = "self-contained",
  overwrite = TRUE
)
#> ✔ STAC catalog written to /tmp/RtmpJxoImx/catalog
```

The resulting directory structure looks like:

    catalog/
      catalog.json
      wetlands/
        collection.json
        wetlands-2024/
          wetlands-2024.json

As in the catalog vignette,
[`write_stac()`](https://stevenpawley.github.io/stacbuildr/reference/write_stac.md)
writes JSON and nothing else: the GeoJSON asset lives in the sibling
`data/` directory, so the written asset href points outside the catalog
tree. If you want to zip the catalog and move it as a unit, copy the
asset under `catalog_dir` first.

## Read back and check

``` r

item_read <- read_stac(file.path(
  catalog_dir,
  "wetlands",
  "wetlands-2024",
  "wetlands-2024.json"
))

item_read$stac_extensions
#> [1] "https://stac-extensions.github.io/table/v1.3.0/schema.json" 
#> [2] "https://stac-extensions.github.io/vector/v0.1.0/schema.json"
item_read$assets[["source"]]$href
#> [1] "../../../data/wetlands.geojson"

result <- validate_stac(item_read)
result$valid
#> [1] TRUE
```

Both extension URIs survived the round trip, and the asset href is now
relative to the item file rather than the absolute path it held in
memory.
[`validate_stac()`](https://stevenpawley.github.io/stacbuildr/reference/validate_stac.md)
runs the package’s own structural checks with no extra dependencies;
[`validate_stac_schema()`](https://stevenpawley.github.io/stacbuildr/reference/validate_stac_schema.md)
goes further and validates against the published JSON schemas.

## Round-trip back to sf

A STAC Item is a GeoJSON Feature, so the `sf` accessors work on it
directly:

``` r

st_as_sf(item)
#> Simple feature collection with 1 feature and 9 fields
#> Geometry type: MULTIPOLYGON
#> Dimension:     XY
#> Bounding box:  xmin: -123.05 ymin: 44.05 xmax: -123.045 ymax: 44.055
#> Geodetic CRS:  WGS 84
#>              id collection             datetime table:columns
#> 1 wetlands-2024       <NA> 2024-05-15T00:00:00Z  list(nam....
#>   table:primary_geometry table:row_count vector:geometry_types vector:mmu
#> 1               geometry               3               Polygon   35587.08
#>   vector:reference_scale                       geometry
#> 1                  10000 MULTIPOLYGON (((-123.05 44....
st_bbox(item)
#>     xmin     ymin     xmax     ymax 
#> -123.050   44.050 -123.045   44.055
```

[`st_as_sf()`](https://r-spatial.github.io/sf/reference/st_as_sf.html)
returns a one-row `sf` with the item’s properties as columns —
`datetime` first — and the footprint as the geometry, which is handy for
overlaying the item against other `sf` layers.
[`st_bbox()`](https://r-spatial.github.io/sf/reference/st_bbox.html) and
[`st_crs()`](https://r-spatial.github.io/sf/reference/st_crs.html) read
straight from the item’s `bbox` field and report EPSG:4326, which STAC
requires whatever the projection of the underlying data is.

## Where to go next

See
[`vignette("stac-catalog")`](https://stevenpawley.github.io/stacbuildr/articles/stac-catalog.md)
for how links work, the three `catalog_type` values, and writing a
catalog from a raster, and
[`vignette("stac-extensions")`](https://stevenpawley.github.io/stacbuildr/articles/stac-extensions.md)
for the full tour of extensions, including item-level versus asset-level
placement.
