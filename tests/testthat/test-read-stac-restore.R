# Round-trip fidelity: write_stac()/write_item() then read_stac() must restore
# not only the values but also the S3 classes of the extension objects that
# were serialised through their as.list() methods.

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

test_that("read_stac restores table_column classes in table:columns", {
  item <- add_table_extension(
    make_item(),
    columns = list(
      table_column(name = "geometry", description = "WKB geometry"),
      table_column(name = "id", type = "int64")
    ),
    row_count = 3
  )
  restored <- round_trip(item)$restored

  cols <- restored$properties[["table:columns"]]
  expect_true(all(vapply(cols, inherits, logical(1), "table_column")))
  expect_equal(cols[[1]]$name, "geometry")
  expect_equal(cols[[1]]$description, "WKB geometry")
  expect_equal(cols[[2]]$type, "int64")
  expect_equal(restored$properties[["table:row_count"]], 3)
})

test_that("read_stac restores eo_band class in bands", {
  item <- add_eo_extension(
    make_item(),
    bands = list(eo_band(name = "B4", common_name = "red"))
  )
  restored <- round_trip(item)$restored

  band <- restored$properties$bands[[1]]
  expect_true(inherits(band, "eo_band"))
  expect_equal(band$name, "B4")
  expect_equal(band$common_name, "red")
})

test_that("read_stac restores raster_band with nested statistics and histogram", {
  item <- add_raster_extension(
    make_item(),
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
    )
  )
  restored <- round_trip(item)$restored

  band <- restored$properties$bands[[1]]
  expect_true(inherits(band, "raster_band"))
  expect_equal(band$scale, 2.75e-5)
  expect_equal(band$data_type, "uint16")
  expect_true(inherits(band$statistics, "raster_statistics"))
  expect_equal(band$statistics$minimum, 0)
  expect_true(inherits(band$histogram, "raster_histogram"))
  expect_equal(band$histogram$buckets, c(1L, 2L, 3L))
})

test_that("read_stac restores pc_schema and pc_statistic classes", {
  item <- add_pointcloud_extension(
    make_item(),
    count = 1000,
    type = "lidar",
    schemas = list(pc_schema(name = "X", size = 8, type = "floating")),
    statistics = list(pc_statistic(name = "X", minimum = 1, maximum = 2))
  )
  restored <- round_trip(item)$restored

  expect_true(inherits(restored$properties[["pc:schemas"]][[1]], "pc_schema"))
  expect_equal(restored$properties[["pc:schemas"]][[1]]$size, 8)
  expect_true(inherits(
    restored$properties[["pc:statistics"]][[1]],
    "pc_statistic"
  ))
  expect_equal(restored$properties[["pc:statistics"]][[1]]$maximum, 2)
})

test_that("read_stac restores render_object class in renders", {
  item <- add_render_extension(
    make_item(),
    renders = list(
      rgb = render_object(assets = "data", title = "RGB", colormap_name = "viridis")
    )
  )
  restored <- round_trip(item)$restored

  ro <- restored$properties$renders$rgb
  expect_true(inherits(ro, "render_object"))
  expect_equal(ro$assets, "data")
  expect_equal(ro$colormap_name, "viridis")
})

test_that("read_stac restores datacube, classification and scientific objects", {
  item <- add_datacube_extension(
    make_item(),
    dimensions = list(
      x = cube_dimension(type = "spatial", axis = "x", extent = c(-122.5, -121.5))
    )
  )
  restored <- round_trip(item)$restored
  expect_true(inherits(
    restored$properties[["cube:dimensions"]]$x,
    "cube_dimension"
  ))

  item <- add_classification_extension(
    make_item(),
    classes = list(classification_class(value = 0, name = "nodata"))
  )
  restored <- round_trip(item)$restored
  expect_true(inherits(
    restored$properties[["classification:classes"]][[1]],
    "classification_class"
  ))

  item <- add_scientific_extension(
    make_item(),
    publications = list(scientific_publication(
      doi = "10.1000/abc",
      citation = "Smith 2022"
    ))
  )
  restored <- round_trip(item)$restored
  expect_true(inherits(
    restored$properties[["sci:publications"]][[1]],
    "scientific_publication"
  ))
})

test_that("read_stac restores extension objects placed on an asset", {
  item <- make_item() |>
    add_asset("data", href = "./data.parquet", roles = c("data")) |>
    add_table_extension(
      columns = list(table_column(name = "id", type = "int64")),
      asset_key = "data"
    )
  restored <- round_trip(item)$restored

  col <- restored$assets$data$extra_fields[["table:columns"]][[1]]
  expect_true(inherits(col, "table_column"))
  expect_equal(col$type, "int64")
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
  item <- add_eo_extension(
    item,
    bands = list(eo_band(name = "B4", common_name = "red"))
  )
  out <- round_trip(item)

  path2 <- tempfile(fileext = ".json")
  on.exit(unlink(path2))
  write_item(out$restored, path2)
  expect_identical(
    readLines(out$path, warn = FALSE),
    readLines(path2, warn = FALSE)
  )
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

  path2 <- tempfile(fileext = ".json")
  on.exit(unlink(path2))
  write_item(out$restored, path2)
  expect_identical(
    readLines(out$path, warn = FALSE),
    readLines(path2, warn = FALSE)
  )
})

test_that("read_stac leaves plain lists alone when constructors reject them", {
  # A foreign file whose table:columns entry has no name cannot be revived;
  # the plain list must come back rather than an error
  item <- make_item()
  path <- tempfile(fileext = ".json")
  on.exit(unlink(path))
  write_item(item, path)
  parsed <- jsonlite::fromJSON(path, simplifyVector = FALSE)
  parsed$properties[["table:columns"]] <- list(list(description = "no name"))
  writeLines(jsonlite::toJSON(parsed, auto_unbox = TRUE, pretty = TRUE), path)

  restored <- read_stac(path)
  expect_type(restored$properties[["table:columns"]][[1]], "list")
  expect_false(inherits(restored$properties[["table:columns"]][[1]], "table_column"))
})
