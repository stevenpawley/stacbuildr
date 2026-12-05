test_that("every S3 print method is registered where dispatch can find it", {
  # Methods filed only in the package's own S3 methods table are invisible to
  # UseMethod() outside this namespace, so they must also be in base's table.
  private <- ls(asNamespace("stacbuildr")[[".__S3MethodsTable__."]])
  base_table <- ls(get(".__S3MethodsTable__.", envir = asNamespace("base")))

  expect_true(all(private %in% base_table))
})

test_that("print dispatches for the document-level classes", {
  local_reproducible_output(unicode = FALSE)

  cases <- list(
    stac_asset = stac_asset(href = "./b4.tif"),
    stac_summaries = stac_summaries(platform = list("landsat-8")),
    stac_provider = stac_provider(name = "USGS"),
    Extent = stac_extent(
      list(c(-180, -90, 180, 90)),
      list(list("2013-01-01T00:00:00Z", NULL))
    ),
    stac_geometry = stac_geometry(type = "Point", coordinates = c(0, 0))
  )

  for (cls in names(cases)) {
    expect_s3_class(cases[[cls]], cls)
    # the raw list dump ends in an "attr(,\"class\")" line; a dispatched method
    # does not
    out <- capture.output(print(cases[[cls]]))
    expect_false(any(grepl("attr(,\"class\")", out, fixed = TRUE)), label = cls)
  }
})

test_that("extension constructors return plain lists, not S3 objects", {
  cases <- list(
    eo_band = eo_band(name = "B4", common_name = "red"),
    raster_band = raster_band(data_type = "uint16"),
    raster_statistics = raster_statistics(minimum = 0, maximum = 1),
    raster_histogram = raster_histogram(
      count = 3,
      min = 0,
      max = 1,
      buckets = c(1, 2, 3)
    ),
    classification_class = classification_class(value = 1, name = "water"),
    classification_bitfield = classification_bitfield(
      offset = 2,
      length = 2,
      classes = list(classification_class(value = 0, name = "none"))
    ),
    scientific_publication = scientific_publication(
      doi = "10.1000/xyz",
      citation = "Someone et al."
    ),
    cube_dimension = cube_dimension(
      type = "spatial",
      axis = "x",
      extent = list(0, 1)
    ),
    cube_variable = cube_variable(dimensions = c("x", "y"), type = "data"),
    table_column = table_column(name = "geom", type = "geometry"),
    pc_schema = pc_schema("X", size = 8, type = "floating"),
    pc_statistic = pc_statistic("X", minimum = 0, maximum = 1)
  )

  for (cls in names(cases)) {
    expect_type(cases[[cls]], "list")
    expect_false(inherits(cases[[cls]], "stac_object"))
  }
})

test_that("every classed object prints in the shared style", {
  local_reproducible_output(unicode = FALSE)

  cases <- list(
    "STAC Asset" = stac_asset(href = "./b4.tif"),
    "STAC Provider" = stac_provider(name = "USGS"),
    "STAC Summaries" = stac_summaries(platform = list("landsat-8"))
  )

  for (title in names(cases)) {
    out <- capture.output(print(cases[[title]]))
    # a "<Title>" header, then aligned "label : value" lines
    expect_identical(out[[1]], as.character(glue::glue("<{title}>")))
    expect_true(any(grepl(" : ", out, fixed = TRUE)), label = title)
  }
})

test_that("metadata helpers expose their fields", {
  expect_equal(stac_asset(href = "./b4.tif")$href, "./b4.tif")
  expect_equal(stac_provider(name = "USGS")$name, "USGS")
  expect_equal(raster_statistics(minimum = 3)$minimum, 3)
  expect_equal(eo_band(name = "B4")$name, "B4")
  expect_equal(classification_class(1)$value, 1L)
  expect_equal(
    classification_bitfield(0, 1, list(classification_class(0)))$offset,
    0L
  )
  expect_equal(
    stac_summaries(platform = "landsat-8")$platform,
    list("landsat-8")
  )
})

test_that("extension sub-objects stay plain inside S3 objects", {
  band <- raster_band(
    data_type = "uint16",
    statistics = raster_statistics(minimum = 1, maximum = 10),
    histogram = raster_histogram(
      count = 3,
      min = 0,
      max = 1,
      buckets = c(1, 2, 3)
    )
  )
  expect_type(band$statistics, "list")
  expect_false(inherits(band$statistics, "stac_object"))
  expect_type(band$histogram, "list")
  expect_false(inherits(band$histogram, "stac_object"))

  item <- stac_item(
    id = "i",
    geometry = list(type = "Point", coordinates = c(0, 0)),
    bbox = c(0, 0, 0, 0),
    datetime = "2023-01-01T00:00:00Z"
  )
  item <- add_asset(item, "B4", href = "./b4.tif", type = "image/tiff")
  expect_s3_class(item$assets$B4, "stac_asset")
})

test_that("the new classes do not leak into JSON", {
  item <- stac_item(
    id = "i",
    geometry = list(type = "Point", coordinates = c(0, 0)),
    bbox = c(0, 0, 0, 0),
    datetime = "2023-01-01T00:00:00Z"
  )
  item <- add_asset(
    item,
    "B4",
    href = "./b4.tif",
    type = "image/tiff",
    roles = "data"
  )
  path <- withr::local_tempfile(fileext = ".json")
  write_item(item, path)

  json <- jsonlite::fromJSON(path, simplifyVector = FALSE)
  expect_named(json$assets$B4, c("href", "type", "roles"))
  expect_equal(json$assets$B4$href, "./b4.tif")
})

test_that("the eo_band class does not leak into JSON", {
  item <- stac_item(
    id = "i",
    geometry = list(type = "Point", coordinates = c(0, 0)),
    bbox = c(0, 0, 0, 0),
    datetime = "2023-01-01T00:00:00Z"
  )
  item <- add_asset(item, "B4", href = "./b4.tif", type = "image/tiff")
  item <- add_eo_extension(
    item,
    bands = list(eo_band(name = "B4", common_name = "red")),
    asset_key = "B4"
  )

  json <- jsonlite::fromJSON(
    jsonlite::toJSON(as.list(item), auto_unbox = TRUE),
    simplifyVector = FALSE
  )
  band <- json$assets$B4$`eo:bands`[[1]]
  expect_named(band, c("name", "common_name"))
})

test_that("str() displays objects without private validation metadata", {
  band <- raster_band(data_type = "uint16")
  output <- capture.output(str(band, max.level = 1))

  expect_match(output[[1]], "List of")
  expect_false(any(grepl("stac_properties|stac_validators", output)))
})
