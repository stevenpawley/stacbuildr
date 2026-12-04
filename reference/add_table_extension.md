# Add Table Extension to a STAC Item

Adds the Table Extension to a STAC Item. The Table Extension provides
fields to describe tabular datasets (e.g. GeoParquet, CSV, flat
GeoPackage/SQLite tables) referenced by an Item, including the columns
present, which column holds the primary geometry, and the number of
rows.

## Usage

``` r
add_table_extension(
  item,
  columns = NULL,
  primary_geometry = NULL,
  row_count = NULL,
  asset_key = NULL
)
```

## Arguments

- item:

  A STAC Item object created with
  [`stac_item()`](https://stevenpawley.github.io/stacbuildr/reference/stac_item.md).

- columns:

  (list, optional) A list of column objects created with
  [`table_column()`](https://stevenpawley.github.io/stacbuildr/reference/table_column.md),
  or plain lists in the `table:columns` JSON form (e.g.
  `list(name = "id", type = "int64")`), one entry per column in the
  table.

- primary_geometry:

  (character, optional) The name of the column that holds the primary
  geometry, for use by libraries such as geopandas or `sf` when a table
  has multiple geometry columns.

- row_count:

  (numeric, optional) The number of rows in the dataset.

- asset_key:

  (character, optional) If provided, adds the table fields to a specific
  asset rather than to the item properties. Useful when an item bundles
  several tabular assets with different schemas.

## Value

The modified STAC Item with Table extension fields added.

## Details

### Extension Schema URI

The Table Extension v1.3.0 schema URI is:
`https://stac-extensions.github.io/table/v1.3.0/schema.json`

### Version 1.2 vs 1.3

v1.3.0 allows the table fields as well as the column objects to sit on
assets (the `asset_key` route used here) and adds
`table:primary_datetime` and `table:primary_key`. It also deprecates
`table:storage_options` and `table:tables`: both are
fsspec/collection-specific and are not written by this package. Tables
are described by the columns and the row count, and the way the file is
opened remains the asset's own responsibility.

### Field Placement

`asset_key` routes every field it can, as in the other
`add_*_extension()` functions: omit it and `table:columns`,
`table:primary_geometry` and `table:row_count` are written to the item
properties; supply it and they are written to that asset instead.

Omitting `asset_key` gives the placement the Table Extension README
describes, which lists those three under "Item Properties and Collection
Fields". Item-level placement is the right default for the common case
of an item wrapping a single table. Per-asset placement is useful when
one item holds several tables; the extension's JSON schema validates
table fields on assets and `item_assets` as well as on properties.

### Column Object Fields

Each entry in `columns` is created with
[`table_column()`](https://stevenpawley.github.io/stacbuildr/reference/table_column.md)
and can include:

- `name`: The column name (required)

- `description`: Description of the column

- `type`: Data type of the column. If the underlying file format has a
  type system (e.g. Parquet), it is recommended to use those type names.

### Recommended Companion Extensions

The Table extension is often used with the **Projection** extension, to
describe the coordinate reference system and spatial bounds of the
table.

## References

Table Extension Specification:
<https://github.com/stac-extensions/table>

## See also

- [`table_column()`](https://stevenpawley.github.io/stacbuildr/reference/table_column.md)
  for creating column objects

- [`stac_item()`](https://stevenpawley.github.io/stacbuildr/reference/stac_item.md)
  for creating STAC Items

## Examples

``` r
item <- stac_item(
  id = "my-parquet-dataset",
  geometry = list(
    type = "Polygon",
    coordinates = list(list(
      c(-105.5, 39.5), c(-104.5, 39.5), c(-104.5, 40.5),
      c(-105.5, 40.5), c(-105.5, 39.5)
    ))
  ),
  bbox = c(-105.5, 39.5, -104.5, 40.5),
  datetime = "2023-06-15T10:30:00Z"
)

cols <- list(
  table_column(name = "geometry", type = "binary", description = "Point geometry"),
  table_column(name = "id", type = "int64"),
  table_column(name = "value", type = "double")
)

item <- item |>
  add_asset(
    "data",
    href = "https://example.com/data.parquet",
    type = "application/vnd.apache.parquet",
    roles = c("data")
  ) |>
  add_table_extension(
    columns = cols,
    primary_geometry = "geometry",
    row_count = 15000,
    asset_key = "data"
  )
```
