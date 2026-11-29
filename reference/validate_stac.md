# Validate a STAC Object

Validates a STAC Catalog, Collection, or Item against the STAC
specification. Checks for required fields, proper structure, and valid
values. This is a fast, offline, hand-written validator; it deliberately
covers things the published JSON schemas cannot express (see
[`validate_stac_schema()`](https://stevenpawley.github.io/stacbuildr/reference/validate_stac_schema.md)):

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
