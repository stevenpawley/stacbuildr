# Changelog

## stacbuildr 0.2.0

### Breaking changes

- The deprecated `preview_from_terra()` alias has been removed; use
  [`thumbnail_from_terra()`](https://stevenpawley.github.io/stacbuildr/reference/thumbnail_from_terra.md)
  instead.

- The `.onLoad()` package hook has been removed; the package no longer
  runs load-time initialisation.

- The `stacbuildr.extension_versions` option is no longer supported; the
  bundled extension schema versions live in a single internal table.

- [`item_from_terra()`](https://stevenpawley.github.io/stacbuildr/reference/item_from_terra.md)
  no longer accepts `add_eo_bands`, which only ever emitted a warning;
  add EO metadata with
  [`add_eo_extension()`](https://stevenpawley.github.io/stacbuildr/reference/add_eo_extension.md)
  instead.

- [`stac_catalog()`](https://stevenpawley.github.io/stacbuildr/reference/stac_catalog.md),
  [`stac_collection()`](https://stevenpawley.github.io/stacbuildr/reference/stac_collection.md),
  and
  [`stac_item()`](https://stevenpawley.github.io/stacbuildr/reference/stac_item.md)
  no longer accept a `type` argument; the required STAC `type` value is
  always set for you.

- Nested extension constructors such as
  [`eo_band()`](https://stevenpawley.github.io/stacbuildr/reference/eo_band.md),
  [`raster_band()`](https://stevenpawley.github.io/stacbuildr/reference/raster_band.md),
  and
  [`table_column()`](https://stevenpawley.github.io/stacbuildr/reference/table_column.md)
  now return plain lists rather than S3 objects; replace class-based
  dispatch or [`inherits()`](https://rdrr.io/r/base/class.html) checks
  with list-based handling.

- [`read_stac()`](https://stevenpawley.github.io/stacbuildr/reference/read_stac.md)
  now recursively loads local child catalogs and Items by default; use
  `recursive = FALSE` for the previous single-file behavior.

- The EO and Raster extensions now target v1.1.0 instead of v2.0.0.
  Bands live in each extension’s own array (`eo:bands`, `raster:bands`)
  rather than the unified `bands` array of STAC 1.1 core, and band
  fields use their bare names (`common_name`, `center_wavelength`,
  `sampling`, `scale`, …), matching the constructor arguments — the
  prefixed spellings (`eo:common_name`, `raster:scale`, …) are no longer
  accepted. Reading existing documents still works: bands are stored as
  plain lists, so fields round-trip under whatever spelling a file uses.

- [`add_eo_extension()`](https://stevenpawley.github.io/stacbuildr/reference/add_eo_extension.md)
  requires an asset with EO bands before adding an Item-level band
  summary. EO common names and Raster band, statistics, and histogram
  inputs are validated against the v1.1 schemas.

- [`add_eo_extension()`](https://stevenpawley.github.io/stacbuildr/reference/add_eo_extension.md)
  and
  [`add_raster_extension()`](https://stevenpawley.github.io/stacbuildr/reference/add_raster_extension.md)
  reject conflicting extension versions rather than mixing declarations;
  legacy fields and declarations must be migrated together. Their schema
  version is pinned to v1.1.0.

- [`add_raster_extension()`](https://stevenpawley.github.io/stacbuildr/reference/add_raster_extension.md)
  now requires `asset_key`: under the Raster extension, `raster:bands`
  is defined on assets, not item properties.
  [`item_from_terra()`](https://stevenpawley.github.io/stacbuildr/reference/item_from_terra.md)
  warns and skips the bands when no `href` was given.

- EO and Raster bands are no longer merged into one object when both
  extensions describe the same bands; each extension keeps its own
  array.

- [`stac_summaries()`](https://stevenpawley.github.io/stacbuildr/reference/stac_summaries.md)
  no longer wraps its fields in `extra_fields`: summaries are stored
  directly on the object, so `summaries$platform` replaces
  `summaries$extra_fields$platform` (matching how `item$properties`
  works). The JSON output is unchanged. The unexported `SpatialExtent`
  and `TemporalExtent` classes are removed —
  [`stac_extent()`](https://stevenpawley.github.io/stacbuildr/reference/stac_extent.md)
  now validates the spatial and temporal halves itself, and
  `extent$spatial` and `extent$temporal` are plain lists. `Extent`
  objects no longer have separate print methods; they print through
  `print.Extent()` only.

### New features

- Datetimes can now be given as R date/time objects anywhere a STAC
  datetime is accepted — `stac_item(datetime = ...)` (and
  `start_datetime` / `end_datetime`),
  [`item_from_terra()`](https://stevenpawley.github.io/stacbuildr/reference/item_from_terra.md)
  /
  [`item_from_sf()`](https://stevenpawley.github.io/stacbuildr/reference/item_from_sf.md),
  and `stac_extent(temporal_interval = ...)`. `POSIXct`/`POSIXlt` are
  converted to UTC honouring their timezone, `Date` means midnight UTC,
  and date-only strings (`"2018-01-01"`) are normalised to midnight UTC.
  Internally everything is stored as an RFC 3339 UTC string
  (`"2023-01-01T00:00:00Z"`, fractional seconds preserved), so
  validation and JSON output are unchanged.

### Improvements

- `sf` and `geojsonsf` moved from Imports to Suggests: building and
  writing catalogs no longer requires the GDAL/PROJ/GEOS stack. The
  spatial helpers
  ([`item_from_sf()`](https://stevenpawley.github.io/stacbuildr/reference/item_from_sf.md),
  [`item_from_terra()`](https://stevenpawley.github.io/stacbuildr/reference/item_from_terra.md),
  the `sf` coercion methods, and the thumbnail functions) ask you to
  install them when needed.

- [`item_from_terra()`](https://stevenpawley.github.io/stacbuildr/reference/item_from_terra.md)
  warns when the raster cannot be added as an asset because no `href`
  was given, instead of only mentioning the bands that were skipped with
  it.

- [`read_stac()`](https://stevenpawley.github.io/stacbuildr/reference/read_stac.md)
  keeps extension sub-objects as plain lists rather than inferring their
  constructors from JSON.

- [`validate_stac()`](https://stevenpawley.github.io/stacbuildr/reference/validate_stac.md)
  now validates much more thoroughly, offline:

  - GeoJSON positions must be finite numbers — `NA`/`NaN`/`Inf`
    coordinates used to pass but serialise to JSON `null`, which the
    official schemas reject. A malformed (multi-value or non-string)
    geometry `type` is now a clean validation error instead of an R
    “condition has length \> 1” crash, as are links with a `NULL` `rel`
    or `href`.
  - `bbox` must contain the geometry (a bbox is the bounding box of the
    geometry per RFC 7946 section 5), with antimeridian-crossing bboxes
    (west \> east) handled correctly.
  - `properties$datetime`, `start_datetime`, `end_datetime`, `created`
    and `updated` must be valid RFC 3339 UTC timestamps
    (calendar-checked, `Z` or `+00:00` only, leap seconds allowed), the
    `datetime` key is required (NULL only alongside both
    `start_datetime` and `end_datetime`), and a range must not end
    before it starts. Collection `extent$temporal` intervals get the
    same endpoint checks, and `extent$spatial$bbox` must contain at
    least one bbox.
  - `stac_version` must be a well-formed version string; versions other
    than the targeted 1.1.0 produce a warning.
  - Link and asset `href` values must be non-empty strings without
    whitespace or control characters (the schemas’ `iri` formats are not
    enforced by ajv, so schema validation never checks href shape).

- [`validate_stac_schema()`](https://stevenpawley.github.io/stacbuildr/reference/validate_stac_schema.md)
  reports a malformed `stac_version` with a clear error instead of a
  schema-download failure. Its docs now state explicitly what the
  published schemas cannot check (ring closure, coordinate ranges, `iri`
  formats), and the test suite pins both sides of that contract:
  negative tests prove schema validation rejects bad objects, and
  cross-checks prove
  [`validate_stac()`](https://stevenpawley.github.io/stacbuildr/reference/validate_stac.md)
  catches the bad geometries the schema lets through.

- Message and label construction now uses {glue} interpolation instead
  of [`sprintf()`](https://rdrr.io/r/base/sprintf.html) format strings
  throughout the package, so a message template and its values are read
  together instead of matched positionally.
  [glue](https://glue.tidyverse.org/) is a new dependency; rendered
  output and message text are unchanged.

### Bug fixes

- [`stac_collection()`](https://stevenpawley.github.io/stacbuildr/reference/stac_collection.md)
  no longer warns twice about an unsupported `stac_version`.

- [`write_stac()`](https://stevenpawley.github.io/stacbuildr/reference/write_stac.md)
  checks for conflicting output paths before writing, preventing one
  tree object from overwriting another.

- [`extent_from_items()`](https://stevenpawley.github.io/stacbuildr/reference/extent_from_items.md)
  orders fractional-second timestamps by their actual values when
  calculating temporal extents.

- Plain-list extension inputs now serialize validated array fields
  correctly, reject partial field-name matches, and preserve omitted
  defaults and extra fields.

- [`validate_stac()`](https://stevenpawley.github.io/stacbuildr/reference/validate_stac.md)
  checks core `bands` placement and band metadata on Items, Collection
  assets, and Item Asset templates.

- [`stac_item()`](https://stevenpawley.github.io/stacbuildr/reference/stac_item.md),
  [`stac_extent()`](https://stevenpawley.github.io/stacbuildr/reference/stac_extent.md),
  and
  [`validate_stac()`](https://stevenpawley.github.io/stacbuildr/reference/validate_stac.md)
  compare fractional-second time ranges accurately, including leap
  seconds.

- [`add_item_assets()`](https://stevenpawley.github.io/stacbuildr/reference/add_item_assets.md)
  declares EO and Raster schemas for copied band metadata and omits
  `raster:bands` with a warning if removing per-asset statistics would
  leave an empty band.

- [`item_from_terra()`](https://stevenpawley.github.io/stacbuildr/reference/item_from_terra.md)
  and
  [`band_from_file()`](https://stevenpawley.github.io/stacbuildr/reference/band_from_file.md)
  place available nodata values on their corresponding Raster bands,
  including reordered layers and nonfinite sentinels.

- [`item_from_terra()`](https://stevenpawley.github.io/stacbuildr/reference/item_from_terra.md)
  accepts `start_datetime` and `end_datetime` directly. A time range no
  longer triggers the “No datetime provided” and “Both ‘datetime’ and
  ‘start_datetime’/‘end_datetime’ provided” warnings, and the range is
  kept instead of being replaced by the current time.

- [`raster_band()`](https://stevenpawley.github.io/stacbuildr/reference/raster_band.md)
  accepts one numeric nodata value or the Raster v1.1 strings `nan`,
  `inf`, and `-inf`, converting R’s nonfinite values to those strings.

- [`item_from_sf()`](https://stevenpawley.github.io/stacbuildr/reference/item_from_sf.md)
  calculates its bounding box from the resulting geometry, avoiding
  containment failures caused by coordinate changes during union.

- [`read_stac()`](https://stevenpawley.github.io/stacbuildr/reference/read_stac.md)
  preserves an Item’s non-null datetime when a range is also present,
  and retains unknown top-level Item fields in `extra_fields` for
  serialization.

- [`extent_from_items()`](https://stevenpawley.github.io/stacbuildr/reference/extent_from_items.md)
  no longer crashes when an Item has no bounding box: non-spatial Items
  are skipped for the spatial extent with an informative message while
  their datetimes still count towards the temporal extent, a clear error
  is raised when no Item has a bbox, and 6-element 3D bboxes are
  normalised to their 2D footprint instead of being read at the wrong
  positions. Non-Item input is rejected up front.

- [`add_item_assets()`](https://stevenpawley.github.io/stacbuildr/reference/add_item_assets.md)
  serialises band objects in `item_assets` in their proper JSON form,
  without stray `extra_fields` keys.

- [`as.list()`](https://rspatial.github.io/terra/reference/as.list.html)
  on a Catalog now runs `extra_fields` through the same conversion as
  Collections, so a Catalog built with an stacbuildr object via `...`
  (e.g. `stac_catalog(..., foo = stac_link(...))`) no longer crashes at
  write time with “No method asJSON S3 class: stac_object”.

- [`geometry_from_sf()`](https://stevenpawley.github.io/stacbuildr/reference/geometry_from_sf.md)
  wraps mixed geometry types (e.g. a polygon plus a point) in an
  explicit GeometryCollection, so
  [`item_from_sf()`](https://stevenpawley.github.io/stacbuildr/reference/item_from_sf.md)
  produces a single valid GeoJSON geometry instead of failing with a
  parse error.

## stacbuildr 0.0.0.9000

First development cycle. The package has not been released, so
everything below is new, and breaking changes are still expected between
commits.

### Specification updates

- The EO and Raster extensions were migrated to v2.0.0. Both dropped
  their own band arrays in favour of the common `bands` array that STAC
  1.1 defines, and moved their fields behind a prefix (`eo:common_name`,
  `raster:scale`). The arguments of
  [`eo_band()`](https://stevenpawley.github.io/stacbuildr/reference/eo_band.md)
  and
  [`raster_band()`](https://stevenpawley.github.io/stacbuildr/reference/raster_band.md)
  keep their short names, so only the serialised keys changed. Because
  both
  [`add_eo_extension()`](https://stevenpawley.github.io/stacbuildr/reference/add_eo_extension.md)
  and
  [`add_raster_extension()`](https://stevenpawley.github.io/stacbuildr/reference/add_raster_extension.md)
  now write to the same array, describing the same bands with each in
  turn merges their fields rather than overwriting.

- `proj:epsg` was replaced by `proj:code`, following v2.0.0 of the
  Projection extension. It is an `AUTHORITY:CODE` string, so codes from
  authorities other than EPSG (such as `OGC:CRS84`) are recorded as
  well.

- [`add_item_assets()`](https://stevenpawley.github.io/stacbuildr/reference/add_item_assets.md)
  no longer declares the `item-assets` extension URI on STAC 1.1.0
  collections, where `item_assets` is part of the Collection spec
  itself. The URI is still declared for earlier STAC versions.

### Extensions

- [`add_projection_extension()`](https://stevenpawley.github.io/stacbuildr/reference/add_projection_extension.md)
  is now exported. The Projection extension fields were previously
  reachable only through
  [`item_from_terra()`](https://stevenpawley.github.io/stacbuildr/reference/item_from_terra.md),
  so an Item built by hand had no way to record its CRS. It takes all
  eight v2.0.0 fields and, like the other extensions, an `asset_key` to
  place them on a single asset.

- Added the Datacube and Table extensions, with their supporting
  constructors
  ([`cube_dimension()`](https://stevenpawley.github.io/stacbuildr/reference/cube_dimension.md),
  [`cube_variable()`](https://stevenpawley.github.io/stacbuildr/reference/cube_variable.md),
  [`table_column()`](https://stevenpawley.github.io/stacbuildr/reference/table_column.md)).

- Added the Classification and Scientific Citation extensions, with
  [`classification_class()`](https://stevenpawley.github.io/stacbuildr/reference/classification_class.md),
  [`classification_bitfield()`](https://stevenpawley.github.io/stacbuildr/reference/classification_bitfield.md)
  and
  [`scientific_publication()`](https://stevenpawley.github.io/stacbuildr/reference/scientific_publication.md).

- Added band presets for common sensors:
  [`landsat_oli_bands()`](https://stevenpawley.github.io/stacbuildr/reference/landsat_oli_bands.md),
  [`sentinel2_msi_bands()`](https://stevenpawley.github.io/stacbuildr/reference/sentinel2_msi_bands.md),
  [`worldview3_bands()`](https://stevenpawley.github.io/stacbuildr/reference/worldview3_bands.md),
  [`skysat_bands()`](https://stevenpawley.github.io/stacbuildr/reference/skysat_bands.md)
  and
  [`planetscope_bands()`](https://stevenpawley.github.io/stacbuildr/reference/planetscope_bands.md).

### Working with catalogs as data

- Catalogs and Collections now answer the generics an R user reaches
  for. [`length()`](https://rdrr.io/r/base/length.html) returns the item
  count, and `[` and `[[` pull Items out by position or by `id`.
  Previously [`length()`](https://rdrr.io/r/base/length.html) returned
  `1` for any catalog, a wrong answer rather than an error, and S7
  objects could not be subset at all.

- [`as.data.frame()`](https://rspatial.github.io/terra/reference/as.data.frame.html)
  returns one row per Item — `id`, `collection`, `datetime`, then a
  column for every property. Items need not share properties; a field
  missing from an Item is `NA`. Properties holding vectors or objects
  (`proj:transform`, `bands`) become list columns.

- [`sf::st_as_sf()`](https://r-spatial.github.io/sf/reference/st_as_sf.html)
  returns that same table with the Item footprints attached as a
  geometry column, in EPSG:4326. Both take `resolve = TRUE` to follow
  `item` links for a catalog read back with
  [`read_stac()`](https://stevenpawley.github.io/stacbuildr/reference/read_stac.md),
  and warn rather than returning a silently empty table when Items are
  linked but not in memory.

- [`sf::st_geometry()`](https://r-spatial.github.io/sf/reference/st_geometry.html),
  [`sf::st_bbox()`](https://r-spatial.github.io/sf/reference/st_bbox.html)
  and
  [`sf::st_crs()`](https://r-spatial.github.io/sf/reference/st_crs.html)
  work on a `stac_item` directly, since an Item is a GeoJSON Feature.

### Integrations

- [`item_from_terra()`](https://stevenpawley.github.io/stacbuildr/reference/item_from_terra.md),
  [`band_from_file()`](https://stevenpawley.github.io/stacbuildr/reference/band_from_file.md)
  and
  [`thumbnail_from_terra()`](https://stevenpawley.github.io/stacbuildr/reference/thumbnail_from_terra.md)
  build Items from rasters, and
  [`item_from_sf()`](https://stevenpawley.github.io/stacbuildr/reference/item_from_sf.md),
  [`geometry_from_sf()`](https://stevenpawley.github.io/stacbuildr/reference/geometry_from_sf.md)
  and
  [`thumbnail_from_sf()`](https://stevenpawley.github.io/stacbuildr/reference/thumbnail_from_sf.md)
  from vector data.

### Writing and validation

- [`write_stac()`](https://stevenpawley.github.io/stacbuildr/reference/write_stac.md)
  gained a `catalog_type` argument aligned with the STAC best-practices
  layouts: `"self-contained"` (relative links throughout and no `self`
  link), `"relative"` (relative links plus an absolute `self` link on
  the root) and `"absolute"` (absolute links, for web hosting). These
  correspond to PySTAC’s `SELF_CONTAINED`, `RELATIVE_PUBLISHED` and
  `ABSOLUTE_PUBLISHED`.

- [`write_stac()`](https://stevenpawley.github.io/stacbuildr/reference/write_stac.md)
  now titles `root`, `parent` and `collection` links with the linked
  object’s `title`, matching PySTAC’s output.
  [`add_root_link()`](https://stevenpawley.github.io/stacbuildr/reference/add_root_link.md)
  gained a `title` argument for the same reason.

- [`validate_stac()`](https://stevenpawley.github.io/stacbuildr/reference/validate_stac.md)
  runs offline structural checks;
  [`validate_stac_schema()`](https://stevenpawley.github.io/stacbuildr/reference/validate_stac_schema.md)
  validates serialised output against the published schemas at
  `schemas.stacspec.org`. Repeated errors produced by walking the schema
  are filtered out of the report.

- Errors, warnings and messages are raised through `cli`, and Catalogs,
  Collections, Items, extents, geometries and validation results all
  print as readable reports rather than S7 internals.

### Bug fixes

- JSON output no longer carries floating-point noise: serialization now
  uses 15 significant digits, so a coordinate like `54.34` is written as
  `54.34` rather than `54.340000000000003`, matching PySTAC’s output.

- [`remove_item()`](https://stevenpawley.github.io/stacbuildr/reference/remove_item.md)
  now drops the Item itself, not just its link.
  [`write_stac()`](https://stevenpawley.github.io/stacbuildr/reference/write_stac.md)
  rebuilds item links from the Items a catalog holds, so removing the
  link alone was undone on write: the removed Item was written to disk
  and relinked. It also left
  [`length()`](https://rdrr.io/r/base/length.html) and
  [`count_items()`](https://stevenpawley.github.io/stacbuildr/reference/count_items.md)
  disagreeing with
  [`get_items()`](https://stevenpawley.github.io/stacbuildr/reference/get_items.md),
  [`as.data.frame()`](https://rspatial.github.io/terra/reference/as.data.frame.html)
  and `[[`.

- Bounding boxes that cross the antimeridian are accepted rather than
  rejected as invalid.

- Adding a child or Item with an id that already exists is now an error.
  [`write_stac()`](https://stevenpawley.github.io/stacbuildr/reference/write_stac.md)
  names each file after the id, so the second would previously have
  overwritten the first while both links survived.

- Ids that cannot be used as directory names are rejected when writing.

- An Item’s `collection` field and its `collection` link are kept in
  step.

- STAC fields that the specification types as arrays stay JSON arrays
  when they hold a single value, instead of collapsing to a scalar.

- Items with a datetime range keep a null `datetime` property, as the
  specification requires.

- The `sf` and `terra` paths compare CRS objects rather than EPSG codes,
  so a CRS with no EPSG code is handled correctly.

- [`geometry_from_sf()`](https://stevenpawley.github.io/stacbuildr/reference/geometry_from_sf.md)
  returns a bare geometry rather than a wrapped object.
