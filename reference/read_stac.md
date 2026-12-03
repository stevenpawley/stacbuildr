# Read a STAC Catalog from Disk

Reads a STAC Catalog, Collection, or Item from a JSON file and returns
the corresponding S3 object (`stac_catalog`, `stac_collection`, or
`stac_item`). By default, follows local `child` and `item` links
recursively and retains the linked objects in memory. Set
`recursive = FALSE` to read one file only.

## Usage

``` r
read_stac(file, recursive = TRUE)
```

## Arguments

- file:

  (character, required) Path to the STAC JSON file.

- recursive:

  (logical) Follow local child and Item links recursively. Default
  `TRUE`; use `FALSE` to read only `file`.

## Value

An S3 object of class `stac_catalog`, `stac_collection`, or `stac_item`,
depending on the `type` field in the JSON.

## Details

Extension sub-objects such as bands and table columns are read as plain
lists, without invoking their constructors. JSON arrays may be
represented as R lists or vectors, so their R representation need not
match the one used to create the file. Core objects, links, assets, and
extents are reconstructed using package constructors and must satisfy
their input checks. Unrecognized top-level fields are retained in the
object's `extra_fields`.

Relative links are resolved against the directory of the file containing
them. Only `child` and `item` links are followed; links such as `root`,
`parent`, and `self` are retained but not followed. Recursive reading
fails for missing files, remote URLs, cycles, duplicate IDs under a
parent, or links to an unexpected object type. Use `recursive = FALSE`
to inspect a file without resolving its links. Loading a large tree can
take substantial time and memory. Hrefs are treated as filesystem paths,
not decoded URI references; percent-encoded paths and `file://` URLs are
not supported.

Writers serialize objects in the package's JSON format, not necessarily
the original formatting or field order. Some optional empty fields are
omitted, foreign members inside geometries and Collection extents are
not retained, and
[`write_item()`](https://stevenpawley.github.io/stacbuildr/reference/write_item.md)
reconciles an Item's collection field and link. Therefore reading and
writing a file does not guarantee an identical file.

## Examples

``` r
if (FALSE) { # \dontrun{
catalog <- read_stac("path/to/catalog.json")
item <- read_stac("path/to/item.json")
} # }
```
