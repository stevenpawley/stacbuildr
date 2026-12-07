# Validate a STAC Object

Validates a STAC Catalog, Collection, or Item against the STAC
specification. Checks for required fields, proper structure, and valid
values. This is a fast, offline, hand-written validator; it checks
selected rules, including requirements not enforced by the published
JSON schemas:

- GeoJSON geometry correctness per RFC 7946: position arity, finite
  numbers, WGS 84 longitude/latitude ranges, linear-ring closure, and
  minimum position counts. The official `geojson.org` schema used by
  [`validate_stac_schema()`](https://stevenpawley.github.io/stacbuildr/reference/validate_stac_schema.md)
  checks structure but *not* ring closure or coordinate ranges, so an
  unclosed ring or a longitude of 200 passes schema validation but is
  caught here.

- `bbox` must contain the geometry (a bbox is the bounding box of the
  geometry per RFC 7946 section 5), with antimeridian-crossing bboxes
  (west \> east) handled correctly.

- `properties$datetime` / `start_datetime` / `end_datetime` (and
  `created` / `updated`) must be valid RFC 3339 UTC timestamps, and a
  range must not end before it starts.

- `stac_version` must be a well-formed version string; versions other
  than the 1.1.0 targeted by this package produce a warning.

- link and asset `href` values must be non-empty strings without
  whitespace or control characters (the schemas' `iri` formats are not
  enforced by ajv, so schema validation never checks href shape).

- STAC 1.1 Item `properties$bands` is allowed only if an Item asset has
  the exact `bands` key. Core `bands` arrays on Item properties, Item
  and Collection assets, and Collection `item_assets` are checked for
  shape, `name`, and fields from the common data-values schema. Empty
  arrays are allowed; empty band objects are rejected by the
  specification prose even though the schema permits them. Item Asset
  templates may not have `href`. This check does not validate band
  extension fields, other common metadata in bands, or all Item Asset
  template requirements. The Item-level placement check follows the
  published 1.1 schema, whose condition differs from the wording in the
  STAC asset documentation.

- Item `properties$eo:bands` is allowed only if an Item asset has the
  exact `eo:bands` key, mirroring the EO v1.1.0 if/then. Like the core
  rule, this tests key presence rather than validity, so it is looser
  than
  [`add_eo_extension()`](https://stevenpawley.github.io/stacbuildr/reference/add_eo_extension.md),
  which also requires the asset's bands to validate. EO band objects
  themselves are not shape-checked here; use
  [`validate_stac_schema()`](https://stevenpawley.github.io/stacbuildr/reference/validate_stac_schema.md)
  for that.

For authoritative validation against the exact JSON Schemas that define
the specification, use
[`validate_stac_schema()`](https://stevenpawley.github.io/stacbuildr/reference/validate_stac_schema.md)
(requires network access).

## Usage

``` r
validate_stac(stac_object, strict = FALSE)
```

## Arguments

- stac_object:

  A STAC object (catalog, collection, or item).

- strict:

  (logical, optional) If TRUE, enforces stricter validation including
  recommended fields. Default is FALSE.

## Value

A `stac_validation` S3 object with properties:

- `valid`: Logical indicating if the object is valid

- `errors`: Character vector of error messages (empty if valid)

- `warnings`: Character vector of warning messages for missing
  recommended fields
