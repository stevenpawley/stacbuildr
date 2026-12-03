# Round-trip fidelity: what write_item()/write_stac() serialise is what
# read_stac() hands back.
#
# Extension sub-objects (bands, table:columns, pc:schemas, renders, ...) are
# stored as the plain lists that serialise to their JSON form, so reading is a
# parse and nothing more -- no class inference, no rebuild. These tests pin
# that contract down: the read model equals the built model, unmodelled
# properties survive verbatim, and re-writing a read object is byte-identical.

geom <- list(type = "Point", coordinates = c(-122.5, 39.5))

make_item <- function(id = "scene") {
  stac_item(
    id = id,
    geometry = geom,
    bbox = c(-122.5, 39.5, -122.5, 39.5),
    datetime = "2023-01-01T00:00:00Z"
  )
}

round_trip <- function(item) {
  # tempfile() paths live in the session tempdir, which testthat cleans up
  path <- tempfile(fileext = ".json")
  write_item(item, path)
  list(restored = read_stac(path), path = path)
}

write_again <- function(x, path) {
  path2 <- tempfile(fileext = ".json")
  write_item(x, path2)
  expect_identical(readLines(path, warn = FALSE), readLines(path2, warn = FALSE))
  unlink(path2)
  return(invisible(path))
}

test_that("extension sub-objects come back as the plain lists that were stored", {
  item <- make_item() |>
    add_table_extension(
      columns = list(
        table_column(name = "geometry", description = "WKB geometry"),
        table_column(name = "id", type = "int64")
      ),
      row_count = 3
    )
  restored <- round_trip(item)$restored

  cols <- restored$properties[["table:columns"]]
  expect_length(cols, 2)
  expect_false(any(vapply(cols, inherits, logical(1), "table_column")))
  expect_identical(cols, item$properties[["table:columns"]])
  expect_equal(cols[[1]]$name, "geometry")
  expect_equal(cols[[1]]$description, "WKB geometry")
  expect_equal(cols[[2]]$type, "int64")
  expect_equal(restored$properties[["table:row_count"]], 3)
})

test_that("a read item and a built item hold the same extension fields", {
  item <- make_item() |>
    add_asset("B4", href = "./b4.tif") |>
    add_eo_extension(
      bands = list(eo_band(name = "B4", common_name = "red", description = "Red")),
      asset_key = "B4"
    ) |>
    add_eo_extension(
      bands = list(eo_band(name = "B4", common_name = "red", description = "Red"))
    )
  item <- item |>
    add_classification_extension(
      classes = list(classification_class(value = 0, name = "nodata"))
    ) |>
    add_scientific_extension(
      publications = list(scientific_publication(
        doi = "10.1000/abc",
        citation = "Smith 2022"
      ))
    ) |>
    add_render_extension(
      renders = list(
        rgb = render_object(assets = "data", title = "RGB", colormap_name = "viridis")
      )
    )

  restored <- round_trip(item)$restored

  expect_identical(
    restored$properties$`eo:bands`,
    item$properties$`eo:bands`
  )
  expect_identical(
    restored$properties[["classification:classes"]],
    item$properties[["classification:classes"]]
  )
  expect_identical(
    restored$properties[["sci:publications"]],
    item$properties[["sci:publications"]]
  )
  expect_identical(
    restored$properties$renders,
    item$properties$renders
  )
})

test_that("nested extension objects keep their values and shape", {
  item <- add_raster_extension(
    make_item() |> add_asset("B4", href = "./b4.tif"),
    bands = list(
      raster_band(
        nodata = 0,
        data_type = "uint16",
        scale = 2.75e-5,
        spatial_resolution = 30,
        statistics = raster_statistics(minimum = 0, maximum = 100, mean = 50),
        histogram = raster_histogram(
          count = 3,
          min = 0,
          max = 100,
          buckets = c(1, 2, 3)
        )
      )
    ),
    asset_key = "B4"
  )
  restored <- round_trip(item)$restored

  band <- restored$assets$B4$extra_fields$`raster:bands`[[1]]
  expect_equal(band$data_type, "uint16")
  expect_equal(band[["scale"]], 2.75e-5)
  expect_equal(band[["spatial_resolution"]], 30)
  expect_equal(band$statistics$minimum, 0)
  # Reading is a pure parse: JSON arrays come back as lists of scalars, so
  # compare the values, not the container shape
  expect_equal(unlist(band[["histogram"]]$buckets), c(1, 2, 3))
})

test_that("an EO band on an item keeps exactly the fields it was given", {
  # Reading is a parse: nothing is rebuilt through a constructor, so a band
  # carrying fields from several extensions keeps them all, in place.
  path <- tempfile(fileext = ".json")
  on.exit(unlink(path), add = TRUE)
  writeLines(
    '{
  "type": "Feature",
  "stac_version": "1.1.0",
  "id": "mixed",
  "geometry": {"type": "Point", "coordinates": [-122.5, 39.5]},
  "bbox": [-122.5, 39.5, -122.5, 39.5],
  "properties": {
    "datetime": "2023-01-01T00:00:00Z",
    "eo:bands": [
      {"name": "B4", "common_name": "red"}
    ]
  },
  "assets": {
    "B4": {
      "href": "https://example.com/b4.tif",
      "eo:bands": [{"name": "B4", "common_name": "red"}],
      "raster:bands": [{"data_type": "uint16", "scale": 2}]
    }
  },
  "links": [],
  "stac_extensions": [
    "https://stac-extensions.github.io/eo/v1.1.0/schema.json",
    "https://stac-extensions.github.io/raster/v1.1.0/schema.json"
  ]
}',
    path
  )

  restored <- read_stac(path)
  expect_named(
    restored$properties$`eo:bands`[[1]],
    c("name", "common_name")
  )
  expect_named(
    restored$assets$B4$extra_fields$`raster:bands`[[1]],
    c("data_type", "scale")
  )
  # A hand-written file may omit fields the constructors default to, and a
  # read must not fill them in: re-writing reproduces what was read
  expect_null(restored$assets$B4$extra_fields$`raster:bands`[[1]][["offset"]])

  # The source file here was written by hand, so compare the two writes this
  # package produces from it
  p1 <- tempfile(fileext = ".json")
  p2 <- tempfile(fileext = ".json")
  on.exit(unlink(c(p1, p2)), add = TRUE)
  write_item(restored, p1)
  write_item(read_stac(p1), p2)
  expect_identical(readLines(p1, warn = FALSE), readLines(p2, warn = FALSE))
})

test_that("both EO and Raster fields on one band survive unchanged", {
  # Bands are stored as plain lists, so an eo:bands entry may also carry
  # raster fields and nothing is renamed or dropped on the way through.
  band <- list(
    name = "B4",
    common_name = "red",
    center_wavelength = 0.665,
    scale = 2.75e-5,
    spatial_resolution = 30,
    data_type = "uint16"
  )
  item <- make_item() |>
    add_asset("B4", href = "./b4.tif") |>
    add_eo_extension(bands = list(band), asset_key = "B4") |>
    add_eo_extension(bands = list(band))
  out <- round_trip(item)

  expect_equal(out$restored$properties$`eo:bands`[[1]], band)
  write_again(out$restored, out$path)
})

test_that("unmodelled properties survive verbatim at any depth", {
  item <- make_item()
  item$properties[["my_ext:object"]] <- list(
    scale = 3,
    nested = list(deeper = list(value = 1, label = "x")),
    array = c(1, 2, 3)
  )
  item$properties[["weird:thing"]] <- c("a", "b")
  out <- round_trip(item)

  expect_equal(out$restored$properties[["my_ext:object"]]$scale, 3)
  expect_equal(
    out$restored$properties[["my_ext:object"]]$nested$deeper$label,
    "x"
  )
  expect_equal(out$restored$properties[["weird:thing"]], c("a", "b"))
  write_again(out$restored, out$path)
})

test_that("a foreign entry no constructor would accept is read without loss", {
  # Nothing is rebuilt on read, so malformed or unknown entries cannot be
  # dropped, silently degraded, or turned into an error.
  item <- make_item()
  path <- tempfile(fileext = ".json")
  on.exit(unlink(path), add = TRUE)
  write_item(item, path)
  parsed <- jsonlite::fromJSON(path, simplifyVector = FALSE)
  parsed$properties[["table:columns"]] <- list(list(description = "no name"))
  parsed$properties$`eo:bands` <- list(list(sampling = "bogus"))
  parsed$properties[["custom:deep"]] <- list(a = list(b = list(c = 1)))
  writeLines(jsonlite::toJSON(parsed, auto_unbox = TRUE, pretty = TRUE), path)

  restored <- read_stac(path)
  expect_identical(
    restored$properties[["table:columns"]],
    list(list(description = "no name"))
  )
  expect_identical(
    restored$properties$`eo:bands`,
    list(list(sampling = "bogus"))
  )
  expect_equal(restored$properties[["custom:deep"]]$a$b$c, 1)

  # The source file here was written by jsonlite directly, so compare the two
  # writes this package produces rather than the file we started from
  p1 <- tempfile(fileext = ".json")
  p2 <- tempfile(fileext = ".json")
  on.exit(unlink(c(p1, p2)), add = TRUE)
  write_item(restored, p1)
  write_item(read_stac(p1), p2)
  expect_identical(readLines(p1, warn = FALSE), readLines(p2, warn = FALSE))
})

test_that("extension objects on an asset come back as plain lists", {
  item <- make_item() |>
    add_asset("data", href = "./data.parquet", roles = c("data")) |>
    add_table_extension(
      columns = list(table_column(name = "id", type = "int64")),
      asset_key = "data"
    )
  restored <- round_trip(item)$restored

  col <- restored$assets$data$extra_fields[["table:columns"]][[1]]
  expect_type(col, "list")
  expect_false(inherits(col, "table_column"))
  expect_equal(col$type, "int64")
})

test_that("collections keep item_assets and their band definitions", {
  item <- make_item() |>
    add_asset("B4", href = "./B4.tif", roles = c("data")) |>
    add_eo_extension(
      bands = list(eo_band(name = "B4", common_name = "red")),
      asset_key = "B4"
    )
  collection <- stac_collection(
    id = "scenes",
    description = "Example",
    license = "CC-BY-4.0",
    extent = stac_extent(
      spatial_bbox = list(c(-123, 39, -122, 40)),
      temporal_interval = list(list("2023-01-01T00:00:00Z", NULL))
    )
  ) |>
    add_item(item) |>
    add_item_assets()

  path <- tempfile(fileext = ".json")
  on.exit(unlink(path), add = TRUE)
  write_catalog(collection, path, overwrite = TRUE)
  restored <- read_stac(path, recursive = FALSE)

  expect_named(restored$extra_fields[["item_assets"]], "B4")
  expect_equal(
    restored$extra_fields[["item_assets"]]$B4$`eo:bands`[[1]]$common_name,
    "red"
  )
})

test_that("a restored item writes back byte-identical JSON", {
  item <- add_table_extension(
    make_item(),
    columns = list(
      table_column(name = "geometry", description = "WKB geometry"),
      table_column(name = "id", type = "int64")
    ),
    row_count = 3
  )
  item <- item |>
    add_asset("B4", href = "./b4.tif") |>
    add_eo_extension(
      bands = list(eo_band(name = "B4", common_name = "red")),
      asset_key = "B4"
    ) |>
    add_eo_extension(bands = list(eo_band(name = "B4", common_name = "red")))
  out <- round_trip(item)

  write_again(out$restored, out$path)
})

test_that("a restored range item keeps datetime null and property order", {
  item <- stac_item(
    id = "range",
    geometry = geom,
    bbox = c(-122.5, 39.5, -122.5, 39.5),
    start_datetime = "2023-01-01T00:00:00Z",
    end_datetime = "2023-02-01T00:00:00Z"
  )
  out <- round_trip(item)

  expect_identical(
    names(out$restored$properties),
    c("datetime", "start_datetime", "end_datetime")
  )
  expect_null(out$restored$properties$datetime)
  write_again(out$restored, out$path)
})

test_that("reading an item preserves an instant alongside its time range", {
  path <- tempfile(fileext = ".json")
  out <- tempfile(fileext = ".json")
  on.exit(unlink(c(path, out)), add = TRUE)
  writeLines(
    '{"type":"Feature","stac_version":"1.1.0","id":"instant-range",
      "geometry":null,"properties":{"datetime":"2023-01-15T00:00:00+00:00",
      "start_datetime":"2023-01-01T00:00:00Z",
      "end_datetime":"2023-02-01T00:00:00Z"},"links":[],"assets":{}}',
    path
  )

  item <- read_stac(path)
  expect_identical(item$properties$datetime, "2023-01-15T00:00:00+00:00")
  expect_identical(item$properties$start_datetime, "2023-01-01T00:00:00Z")
  expect_identical(item$properties$end_datetime, "2023-02-01T00:00:00Z")
  write_item(item, out)
  expect_equal(
    jsonlite::fromJSON(out, simplifyVector = FALSE)$properties,
    jsonlite::fromJSON(path, simplifyVector = FALSE)$properties
  )
})

test_that("reading and writing preserves foreign top-level Item fields", {
  path <- tempfile(fileext = ".json")
  out <- tempfile(fileext = ".json")
  on.exit(unlink(c(path, out)), add = TRUE)
  writeLines(
    '{"type":"Feature","stac_version":"1.1.0","id":"foreign",
      "geometry":null,"properties":{"datetime":"2023-01-01T00:00:00Z",
      "custom:arrays":[[1],[1,2],[],{},[1,null,"x"]]},
      "links":[],"assets":{},"custom:field":{"single":[1],
      "empty_object":{},"empty_array":[],"null":null},
      "extra_fields":["foreign"],"custom:null":null}',
    path
  )

  item <- read_stac(path)
  expect_named(item$extra_fields, c("custom:field", "extra_fields", "custom:null"))
  expect_null(item$extra_fields[["custom:null"]])
  write_item(item, out)
  expect_equal(
    jsonlite::fromJSON(out, simplifyVector = FALSE),
    jsonlite::fromJSON(path, simplifyVector = FALSE),
    ignore_attr = FALSE
  )
})

test_that("writers accept plain lists wherever they accept classed objects", {
  plain <- list(list(name = "id", type = "int64"))
  item <- add_table_extension(make_item(), columns = plain)
  expect_identical(item$properties[["table:columns"]], plain)

  renders <- list(rgb = list(assets = "data", title = "RGB"))
  item <- add_render_extension(make_item(), renders = renders)
  expect_equal(item$properties$renders$rgb$title, "RGB")

  # The serialised form of a classed object and its plain equivalent agree,
  # which is what makes accepting a plain list for validation sound.
  expect_identical(
    add_table_extension(
      make_item(),
      columns = list(table_column(name = "id", type = "int64"))
    )$properties[["table:columns"]],
    plain
  )
})

test_that("writers still reject values their constructor refuses", {
  expect_error(
    add_table_extension(make_item(), columns = list(list(description = "x"))),
    "not a valid table_column object"
  )
  expect_error(
    add_pointcloud_extension(
      make_item(),
      count = 1,
      type = "lidar",
      schemas = list(list(size = 1))
    ),
    "not a valid Schema object"
  )
  expect_error(
    add_raster_extension(
      make_item() |> add_asset("B4", href = "./b4.tif"),
      bands = list(list(sampling = "bogus")),
      asset_key = "B4"
    ),
    "not a valid STAC band object"
  )
})

test_that("every extension sub-object validates back from its stored form", {
  # The as_*() helpers run a stored plain list through its constructor to
  # validate it: the result must be a plain list whose JSON form is identical
  # to what was stored.
  cases <- list(
    list(cls = "eo_band", x = eo_band(name = "B4", common_name = "red")),
    list(
      cls = "raster_band",
      x = raster_band(
        data_type = "uint16",
        scale = 2.75e-5,
        statistics = raster_statistics(minimum = 0, maximum = 1),
        histogram = raster_histogram(
          count = 3,
          min = 0,
          max = 1,
          buckets = c(1, 2, 3)
        )
      )
    ),
    list(cls = "table_column", x = table_column(name = "id", type = "int64")),
    list(
      cls = "classification_class",
      x = classification_class(value = 0, name = "nodata")
    ),
    list(
      cls = "classification_bitfield",
      x = classification_bitfield(
        offset = 0,
        length = 4,
        classes = list(classification_class(value = 0, name = "nodata"))
      )
    ),
    list(cls = "pc_schema", x = pc_schema(name = "X", size = 8, type = "floating")),
    list(
      cls = "pc_statistic",
      x = pc_statistic(name = "X", minimum = 1, maximum = 2)
    ),
    list(
      cls = "cube_dimension",
      x = cube_dimension(type = "spatial", axis = "x", extent = c(0, 1))
    ),
    list(
      cls = "cube_variable",
      x = cube_variable(
        type = "data",
        dimensions = c("x", "y"),
        data_type = "float32"
      )
    ),
    list(cls = "render_object", x = render_object(assets = "data", bidx = 1)),
    list(
      cls = "scientific_publication",
      x = scientific_publication(doi = "10.1000/abc", citation = "Smith 2022")
    )
  )

  constructors <- list(
    eo_band = eo_band,
    raster_band = raster_band,
    table_column = table_column,
    classification_class = classification_class,
    classification_bitfield = classification_bitfield,
    pc_schema = pc_schema,
    pc_statistic = pc_statistic,
    cube_dimension = cube_dimension,
    cube_variable = cube_variable,
    render_object = render_object,
    scientific_publication = scientific_publication
  )

  for (case in cases) {
    plain <- stacbuildr:::stac_to_nested_list(case$x)
    expect_false(inherits(plain, "stac_object"), label = case$cls)

    # The write path validates a read-back (plain) object through the
    # constructor but stores the input verbatim
    stored <- stacbuildr:::validate_extension_objects(
      list(plain),
      constructors[[case$cls]],
      "x",
      case$cls
    )
    expect_identical(stored, list(plain))
  }
})
