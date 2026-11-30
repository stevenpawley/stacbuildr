#' stacbuildr: Create, Validate and Search Static STAC Catalogs in R
#'
#' @description
#' `stacbuildr` provides functions for creating, reading, validating, writing,
#' and searching **static** STAC (SpatioTemporal Asset Catalog) documents —
#' Catalogs, Collections, and Items stored as plain JSON files that any web
#' server or file system can serve, with no database or running service.
#' Static catalogs can be searched client-side with [search_items()], which
#' `rstac` does not provide; for STAC *APIs* (services with a `/search`
#' endpoint) use the \pkg{rstac} package instead. The package also supports
#' common STAC extensions (Raster, EO, Classification, Scientific, and more).
#'
#' ## Object Types
#'
#' The package uses validated **S3 classes** for core STAC structures and
#' metadata helper objects.
#'
#' ### S3 objects (use `$` to access fields)
#'
#' The primary STAC document types and most extension helper objects are S3
#' objects backed by named lists. Use `$` to read or modify declared fields:
#'
#' | Constructor | Class | Example access |
#' | --- | --- | --- |
#' | [stac_asset()] | `stac_asset` | `asset$href`, `asset$extra_fields` |
#' | [stac_provider()] | `stac_provider` | `provider$name`, `provider$roles` |
#' | [stac_item()] | `stac_item` | `item$id`, `item$assets` |
#' | [stac_geometry()] | `stac_geometry` | `geometry$type` |
#' | [stac_link()] | `stac_link` | `link$rel`, `link$href` |
#' | [stac_catalog()] | `stac_catalog` | `catalog$title` |
#' | [stac_collection()] | `stac_collection` | `collection$description` |
#' | [raster_band()] | `raster_band` | `band$data_type`, `band$scale` |
#' | [raster_statistics()] | `raster_statistics` | `stats$minimum` |
#' | [raster_histogram()] | `raster_histogram` | `hist$buckets` |
#' | [eo_band()] | `eo_band` | `band$common_name` |
#' | [scientific_publication()] | `scientific_publication` | `publication$doi` |
#' | [table_column()] | `table_column` | `column$name` |
#' | [pc_schema()] | `pc_schema` | `schema$size` |
#' | [pc_statistic()] | `pc_statistic` | `statistic$minimum` |
#' | [render_object()] | `render_object` | `render$assets` |
#' | [cube_dimension()] | `cube_dimension` | `dimension$axis` |
#' | [cube_variable()] | `cube_variable` | `variable$dimensions` |
#' | [classification_class()] | `classification_class` | `class$value` |
#' | [classification_bitfield()] | `classification_bitfield` | `bitfield$classes` |
#' | [stac_summaries()] | `stac_summaries` | `summaries$extra_fields` |
#' | [validate_stac()] | `stac_validation` | `result$valid`, `result$errors` |
#' | [stac_extent()] | `Extent` | `extent$spatial`, `extent$temporal` |
#'
#' Note that `stac_collection` extends `stac_catalog`, so
#' `inherits(x, "stac_catalog")` is also true for a Collection.
#'
#' ### Dictionaries (use `[[ ]]` to access entries)
#'
#' STAC permits arbitrary keys in dictionaries such as an Item's `properties`
#' and `assets`, and an Asset's `extra_fields`. These containers remain named
#' lists. Use `[[ ]]` when the key is held in a variable or is not a syntactic
#' R name; `$` is also available for ordinary literal names:
#'
#' ```r
#' item$properties[["datetime"]]
#' item$assets[["B4"]]$href
#' item$assets[["B4"]]$extra_fields[["bands"]]
#' ```
#'
#' Both access styles are idiomatic R: `$` is convenient for known names and
#' `[[ ]]` is the right choice for computed names.
#'
#' ## Printing
#'
#' Catalogs, Collections and Items print a coloured summary. Fields that hold
#' more than one value (assets, links, properties, children, items,
#' extensions, providers, summaries) are shown as collapsed sections marked
#' with a `▸` arrow, listing a count and a short preview. Expand them with
#' the `expand` argument:
#'
#' ```r
#' print(item)                          # everything collapsed
#' print(item, expand = TRUE)           # expand every section
#' print(item, expand = c("assets"))    # expand only the assets
#' ```
#'
#' Two options change the defaults:
#'
#' * `stacbuildr.print.expand` - the default value of `expand`, e.g.
#'   `options(stacbuildr.print.expand = TRUE)` to always print in full.
#' * `stacbuildr.print.hint` - set to `FALSE` to suppress the footer that
#'   reports how many sections were collapsed.
#'
#' Extension metadata is shown wherever it is stored: item-level fields such
#' as `"sci:doi"` or `"eo:cloud_cover"` appear in the `properties` section,
#' asset-level fields such as `"bands"` or `"classification:classes"` appear
#' under the asset that carries them, and the declared schema URIs are listed
#' in the `extensions` section by name and version. Arrays of objects are
#' summarised by the name of each object, e.g. `bands [B4, B5]`.
#'
#' Colour and the box-drawing characters come from \pkg{cli} and are dropped
#' automatically when the console does not support them (log files, knitr,
#' `R CMD check`). Use `options(cli.num_colors = 1)` to turn colour off.
#'
#' ## Typical Workflow
#'
#' ```r
#' library(stacbuildr)
#'
#' # 1. Create a STAC Item (validated S3 object)
#' item <- stac_item(
#'   id       = "my-scene",
#'   geometry = list(type = "Point", coordinates = c(-105, 40)),
#'   bbox     = c(-105, 40, -105, 40),
#'   datetime = "2024-06-01T00:00:00Z"
#' )
#'
#' # 2. Add an asset (S3 object embedded in the item)
#' item <- add_asset(
#'   item,
#'   key   = "B4",
#'   href  = "https://example.com/B4.tif",
#'   type  = "image/tiff; application=geotiff",
#'   roles = "data"
#' )
#'
#' # 3. Describe the band with the Raster extension
#' band <- raster_band(
#'   data_type          = "uint16",
#'   nodata             = 0,
#'   scale              = 0.0001,
#'   spatial_resolution = 30,
#'   statistics         = raster_statistics(minimum = 1, maximum = 10000)
#' )
#'
#' item <- add_raster_extension(item, bands = list(band), asset_key = "B4")
#'
#' # 4. Access known fields with $ and dynamic dictionary entries with [[ ]]
#' item$id
#' item$geometry$type
#' item$assets[["B4"]]$href
#' band$scale
#'
#' # 5. Write to disk
#' write_item(item, "my-scene.json")
#' ```
#'
#' @seealso
#' * [stac_item()], [stac_catalog()], [stac_collection()] for creating STAC
#'   documents
#' * [write_item()], [write_catalog()], [write_stac()] for writing to disk
#' * [read_stac()] for reading STAC JSON files
#' * [search_items()] for searching a static catalog by bbox, datetime,
#'   collection, or properties
#' * [validate_stac()] for validating against the STAC specification
#' * The \pkg{rstac} package for searching STAC APIs
#'
#' @references
#' STAC Specification: \url{https://stacspec.org}
#'
#' @importFrom stats setNames
#' @importFrom sf st_as_sf st_bbox st_crs st_geometry
#' @importFrom utils modifyList tail
#' @docType package
#' @name stacbuildr-package
#' @aliases stacbuildr
"_PACKAGE"
