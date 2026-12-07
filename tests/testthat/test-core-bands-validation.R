core_bands_item <- function(..., assets = list()) {
  stac_item(
    id = "bands-item",
    geometry = NULL,
    datetime = "2024-01-01T00:00:00Z",
    assets = assets,
    ...
  )
}

core_bands_collection <- function(...) {
  stac_collection(
    id = "bands-collection",
    description = "Collection with band metadata",
    license = "CC0-1.0",
    extent = stac_extent(
      spatial_bbox = list(c(0, 0, 1, 1)),
      temporal_interval = list(list(NULL, NULL))
    ),
    ...
  )
}

test_that("Item properties need an exact core bands key on at least one asset", {
  placement <- paste(
    "Field 'properties$bands' is only allowed when at least one",
    "Item asset has a 'bands' key"
  )
  item <- core_bands_item(bands = list())
  expect_identical(validate_stac(item)$errors, placement)

  item$assets$legacy <- stac_asset(
    "legacy.tif",
    `eo:bands` = list(list(name = "B1")),
    bands_extra = list(list(name = "B1"))
  )
  expect_identical(validate_stac(item)$errors, placement)

  item$assets$data <- stac_asset("data.tif", bands = list())
  expect_identical(validate_stac(item)$errors, character())
  item$properties$bands <- numeric()
  expect_identical(validate_stac(item)$errors, character())
  item$properties$bands <- NULL
  expect_identical(validate_stac(item)$errors, character())

  item$properties["bands"] <- list(NULL)
  expect_identical(
    validate_stac(item)$errors,
    "properties$bands must be an array of band objects"
  )
  item$assets$data <- stac_asset("data.tif", bands = NULL)
  item$properties$bands <- list(list(name = "B1"))
  expect_identical(
    validate_stac(item)$errors,
    "assets['data']$bands must be an array of band objects"
  )
})

test_that("Item properties need an exact eo:bands key on at least one asset", {
  placement <- paste(
    "Field 'properties$eo:bands' is only allowed when at least one",
    "Item asset has a 'eo:bands' key"
  )
  item <- core_bands_item(`eo:bands` = list(list(name = "B1")))
  expect_identical(validate_stac(item)$errors, placement)

  # Key presence is what counts, not validity: an empty array still unlocks it,
  # which is looser than add_eo_extension() but matches the EO v1.1.0 if/then.
  item$assets$legacy <- stac_asset(
    "legacy.tif",
    bands = list(list(name = "B1")),
    `eo:bands` = list()
  )
  expect_identical(validate_stac(item)$errors, character())

  item$assets$legacy <- stac_asset(
    "legacy.tif",
    bands = list(list(name = "B1"))
  )
  expect_identical(validate_stac(item)$errors, placement)
})

test_that("valid core bands survive Item and Collection serialization", {
  bands <- list(
    list(
      name = "B1",
      data_type = "uint16",
      nodata = -9999,
      unit = "K",
      statistics = list(
        minimum = -3,
        maximum = 320,
        mean = 250,
        stddev = 10,
        count = 0,
        valid_percent = 100
      )
    ),
    list(nodata = "nan"),
    list(nodata = "inf"),
    list(nodata = "-inf", statistics = list(valid_percent = 0)),
    list(`other:custom` = list(arbitrary = NULL)),
    list(statistics = list(`other:summary` = "custom"))
  )
  item <- core_bands_item(
    properties = list(bands = bands),
    assets = list(data = stac_asset("data.tif", bands = bands))
  )
  collection <- core_bands_collection(
    assets = list(data = stac_asset("data.tif", bands = bands)),
    item_assets = list(data = list(type = "image/tiff", bands = bands))
  )
  for (object in list(item, collection)) {
    before <- serialize(object, NULL)
    json <- stac_to_json(object)
    expect_identical(validate_stac(object)$errors, character())
    expect_identical(object, unserialize(before))

    parsed <- jsonlite::fromJSON(json, simplifyVector = FALSE)
    restored <- if (inherits(object, "stac_item")) {
      parse_stac_item(parsed)
    } else {
      parse_stac_collection(parsed)
    }
    expect_identical(validate_stac(restored)$errors, character())
    expect_identical(stac_to_json(restored), json)
  }
})

test_that("core bands preserve the difference between JSON objects and arrays", {
  item <- core_bands_item(
    assets = list(data = stac_asset("data.tif", bands = list()))
  )
  for (bad in list(
    "B1",
    list(name = "B1"),
    list(first = list(name = "B1")),
    setNames(list(list(name = "B1")), ""),
    setNames(list(), character())
  )) {
    item$properties$bands <- bad
    expect_identical(
      validate_stac(item)$errors,
      "properties$bands must be an array of band objects"
    )
  }

  item$properties$bands <- list(
    NULL,
    list(),
    setNames(list(), character()),
    list("B1")
  )
  expect_identical(
    validate_stac(item)$errors,
    c(
      "properties$bands[1] must be a band object",
      "properties$bands[2] must be a band object",
      "properties$bands[3] must have at least one property",
      "properties$bands[4] must be a band object"
    )
  )

  # Parsed homogeneous scalar arrays can become vectors, but are still invalid.
  item$properties$bands <- list("B1", "B2")
  parsed <- jsonlite::fromJSON(stac_to_json(item), simplifyVector = FALSE)
  expect_identical(
    validate_stac(parse_stac_item(parsed))$errors,
    c(
      "properties$bands[1] must be a band object",
      "properties$bands[2] must be a band object"
    )
  )
})

test_that("malformed core band fields produce indexed errors without changing the Item", {
  item <- core_bands_item(
    assets = list(
      data = stac_asset(
        "data.tif",
        bands = list(
          list(
            name = NULL,
            unit = NA_character_,
            data_type = "uint12",
            nodata = NaN
          ),
          list(
            name = I("B1"),
            unit = list("m"),
            data_type = list("uint8"),
            nodata = TRUE
          ),
          list(statistics = list()),
          list(statistics = setNames(list(), character())),
          list(
            statistics = list(
              minimum = Inf,
              maximum = "10",
              mean = c(1, 2),
              stddev = NULL,
              count = 1.5,
              valid_percent = 101
            )
          ),
          list(statistics = list(count = -1, valid_percent = -1)),
          list(statistics = list(count = I(1), valid_percent = matrix(0)))
        )
      )
    )
  )
  before <- serialize(item, NULL)
  errors <- validate_stac(item)$errors
  expect_identical(
    sub(" must.*$", "", errors),
    paste0(
      "assets['data']$bands",
      c(
        "[1]$name",
        "[1]$unit",
        "[1]$data_type",
        "[1]$nodata",
        "[2]$name",
        "[2]$unit",
        "[2]$data_type",
        "[2]$nodata",
        "[3]$statistics",
        "[4]$statistics",
        "[5]$statistics$minimum",
        "[5]$statistics$maximum",
        "[5]$statistics$mean",
        "[5]$statistics$stddev",
        "[5]$statistics$count",
        "[5]$statistics$valid_percent",
        "[6]$statistics$count",
        "[6]$statistics$valid_percent",
        "[7]$statistics$count",
        "[7]$statistics$valid_percent"
      )
    )
  )
  expect_identical(item, unserialize(before))
})

test_that("band descriptions must be non-empty strings", {
  item <- core_bands_item(
    assets = list(
      data = stac_asset(
        "data.tif",
        bands = list(list(description = ""), list(description = 1))
      )
    )
  )
  expect_identical(
    validate_stac(item)$errors,
    c(
      "assets['data']$bands[1]$description must be a non-empty string",
      "assets['data']$bands[2]$description must be a non-empty string"
    )
  )
})

test_that("Collection assets and item asset templates have distinct href rules", {
  collection <- core_bands_collection(
    assets = list(data = stac_asset("data.tif", bands = NULL)),
    item_assets = list(
      data = list(type = "image/tiff", bands = list(list(name = 1))),
      bad_href = list(title = "Template", href = NULL, bands = list())
    )
  )
  parsed <- jsonlite::fromJSON(stac_to_json(collection), simplifyVector = FALSE)
  expect_identical(
    validate_stac(parse_stac_collection(parsed))$errors,
    c(
      "assets['data']$bands must be an array of band objects",
      "item_assets['data']$bands[1]$name must be a string",
      "item_assets['bad_href']$href is prohibited in an Item Asset template"
    )
  )
  collection$assets$data$href <- NULL
  before <- serialize(collection, NULL)
  expect_identical(
    validate_stac(collection)$errors,
    c(
      "assets['data']$bands must be an array of band objects",
      "Asset 'data' must have a non-empty 'href' string",
      "item_assets['data']$bands[1]$name must be a string",
      "item_assets['bad_href']$href is prohibited in an Item Asset template"
    )
  )
  expect_identical(collection, unserialize(before))

  collection <- core_bands_collection(item_assets = list(data = NULL))
  expect_identical(
    validate_stac(collection)$errors,
    "item_assets['data'] must be an object"
  )
  collection$extra_fields["item_assets"] <- list(NULL)
  expect_identical(
    validate_stac(collection)$errors,
    "Field 'item_assets' must be an object"
  )
})
