# Fixtures: a root catalog with two collections; col-a has a point item with
# an instant datetime and a ranged item with the EO extension declared,
# col-b has one high-cloud-cover item far away.

search_test_item <- function(
  id,
  coords,
  bbox,
  datetime,
  cloud,
  start = NULL,
  end = NULL
) {
  stac_item(
    id = id,
    geometry = list(type = "Point", coordinates = coords),
    bbox = bbox,
    datetime = datetime,
    start_datetime = start,
    end_datetime = end,
    properties = list(`eo:cloud_cover` = cloud, platform = "landsat-8")
  )
}

search_test_catalog <- function() {
  a1 <- search_test_item(
    "a1",
    c(0, 0),
    c(0, 0, 0, 0),
    "2020-06-01T00:00:00Z",
    10
  )
  a2 <- search_test_item(
    "a2",
    c(10.5, 10.5),
    c(10, 10, 11, 11),
    NULL,
    30,
    start = "2021-01-01T00:00:00Z",
    end = "2021-12-31T00:00:00Z"
  )
  a2$stac_extensions <- "https://stac-extensions.github.io/eo/v2.0.0/schema.json"
  b1 <- search_test_item(
    "b1",
    c(50, 50),
    c(50, 50, 50, 50),
    "2022-03-01T00:00:00Z",
    80
  )

  col_a <- stac_collection(
    id = "col-a",
    description = "A",
    license = "MIT",
    extent = stac_extent(
      spatial_bbox = list(c(-1, -1, 12, 12)),
      temporal_interval = list(list("2020-01-01T00:00:00Z", "2022-01-01T00:00:00Z"))
    )
  ) |>
    add_item(a1) |>
    add_item(a2)

  col_b <- stac_collection(
    id = "col-b",
    description = "B",
    license = "MIT",
    extent = stac_extent(
      spatial_bbox = list(c(49, 49, 51, 51)),
      temporal_interval = list(list("2022-01-01T00:00:00Z", NULL))
    )
  ) |>
    add_item(b1)

  stac_catalog(id = "root", description = "root") |>
    add_child(col_a) |>
    add_child(col_b)
}

result_ids <- function(res) {
  unname(vapply(res, function(i) i$id, character(1)))
}

test_that("search_items returns every item with no filters", {
  catalog <- search_test_catalog()
  result <- search_items(catalog)
  expect_type(result, "list")
  expect_setequal(result_ids(result), c("a1", "a2", "b1"))
  expect_named(result, c("a1", "a2", "b1"), ignore.order = TRUE)
  expect_true(all(vapply(result, inherits, logical(1), what = "stac_item")))
})

test_that("search_items accepts a single item", {
  item <- search_test_item("solo", c(0, 0), c(0, 0, 0, 0), "2020-06-01T00:00:00Z", 5)
  expect_length(search_items(item), 1L)
  expect_length(search_items(item, bbox = c(1, 1, 2, 2)), 0L)
})

test_that("search_items filters by bbox, including antimeridian crossing", {
  catalog <- search_test_catalog()
  expect_setequal(
    result_ids(search_items(catalog, bbox = c(-1, -1, 1, 1))),
    "a1"
  )
  expect_setequal(
    result_ids(search_items(catalog, bbox = c(9, 9, 12, 12))),
    "a2"
  )
  # west > east crosses the antimeridian; nothing lives near 180 here
  expect_length(search_items(catalog, bbox = c(170, -20, -170, 20)), 0L)
})

test_that("search_items filters by a GeoJSON intersects geometry", {
  catalog <- search_test_catalog()
  poly <- list(
    type = "Polygon",
    coordinates = list(list(c(9, 9), c(12, 9), c(12, 12), c(9, 12), c(9, 9)))
  )
  expect_setequal(result_ids(search_items(catalog, intersects = poly)), "a2")
  # an sf geometry works too
  sfc <- sf::st_sfc(sf::st_point(c(0, 0)), crs = 4326)
  expect_setequal(result_ids(search_items(catalog, intersects = sfc)), "a1")
})

test_that("search_items rejects bbox together with intersects", {
  expect_error(
    search_items(
      search_test_catalog(),
      bbox = c(0, 0, 1, 1),
      intersects = list(type = "Point", coordinates = c(0, 0))
    ),
    "only one of"
  )
})

test_that("search_items filters by datetime instant and ranges", {
  catalog <- search_test_catalog()
  expect_setequal(
    result_ids(search_items(catalog, datetime = "2020-06-01T00:00:00Z")),
    "a1"
  )
  expect_setequal(
    result_ids(search_items(
      catalog,
      datetime = "2021-01-01T00:00:00Z/2021-12-31T23:59:59Z"
    )),
    "a2"
  )
  # open-ended range catches the 2022 item
  expect_setequal(
    result_ids(search_items(catalog, datetime = "2022-01-01T00:00:00Z/..")),
    "b1"
  )
  # range boundaries are inclusive (overlap semantics)
  expect_setequal(
    result_ids(search_items(catalog, datetime = "2021-12-31T00:00:00Z/..")),
    c("a2", "b1")
  )
})

test_that("search_items validates datetime and bbox arguments", {
  catalog <- search_test_catalog()
  expect_error(search_items(catalog, datetime = "not-a-date"), "RFC 3339")
  expect_error(
    search_items(catalog, datetime = "2022-01-01T00:00:00Z/2020-01-01T00:00:00Z"),
    "must not be before"
  )
  expect_error(search_items(catalog, bbox = c(0, 0, 200, 1)), "longitudes")
  expect_error(search_items(catalog, bbox = c(0, 20, 1, 10)), "south")
  expect_error(search_items(catalog, bbox = c(0, 0, 1)), "length 4")
})

test_that("search_items filters by collections, ids, and extensions", {
  catalog <- search_test_catalog()
  expect_setequal(
    result_ids(search_items(catalog, collections = "col-b")),
    "b1"
  )
  expect_setequal(result_ids(search_items(catalog, ids = "a2")), "a2")
  expect_setequal(
    result_ids(search_items(
      catalog,
      extensions = "https://stac-extensions.github.io/eo/v2.0.0/schema.json"
    )),
    "a2"
  )
})

test_that("search_items filters by properties with operators", {
  catalog <- search_test_catalog()
  expect_setequal(
    result_ids(search_items(
      catalog,
      properties = list(`eo:cloud_cover` = list("<" = 20))
    )),
    "a1"
  )
  expect_setequal(
    result_ids(search_items(catalog, properties = list(platform = "landsat-8"))),
    c("a1", "a2", "b1")
  )
  expect_setequal(
    result_ids(search_items(
      catalog,
      properties = list(`eo:cloud_cover` = list("in" = c(10, 80)))
    )),
    c("a1", "b1")
  )
  expect_length(
    search_items(catalog, properties = list(`eo:cloud_cover` = list(">" = 100))),
    0L
  )
  # items missing the property never match
  expect_length(search_items(catalog, properties = list(missing_prop = 1)), 0L)
})

test_that("search_items applies a predicate and a limit", {
  catalog <- search_test_catalog()
  expect_setequal(
    result_ids(search_items(
      catalog,
      predicate = function(i) i$properties[["eo:cloud_cover"]] > 50
    )),
    "b1"
  )
  expect_length(search_items(catalog, limit = 2), 2L)
  expect_length(search_items(catalog, limit = 0), 0L)
  expect_error(search_items(catalog, limit = -1), "limit")
  expect_error(
    search_items(catalog, predicate = "not a function"),
    "predicate"
  )
})

test_that("search_items combines filters with AND", {
  catalog <- search_test_catalog()
  expect_setequal(
    result_ids(search_items(
      catalog,
      bbox = c(-1, -1, 12, 12),
      datetime = "2020-01-01T00:00:00Z/2020-12-31T00:00:00Z"
    )),
    "a1"
  )
})

test_that("search_items_sf returns an sf table of matches", {
  catalog <- search_test_catalog()
  res <- search_items_sf(catalog, bbox = c(-1, -1, 12, 12))
  expect_s3_class(res, "sf")
  expect_setequal(res$id, c("a1", "a2"))
  expect_equal(sf::st_crs(res)$epsg, 4326)
  expect_true("eo:cloud_cover" %in% names(res))
  expect_s3_class(sf::st_geometry(res), "sfc")

  empty <- search_items_sf(catalog, bbox = c(170, -20, -170, 20))
  expect_s3_class(empty, "sf")
  expect_equal(nrow(empty), 0L)
})

test_that("search_items resolves items from disk with extent pruning", {
  catalog <- search_test_catalog()
  dir <- withr::local_tempdir()
  write_stac(catalog, dir, catalog_type = "self-contained", overwrite = TRUE)

  on_disk <- read_stac(file.path(dir, "catalog.json"))
  # nothing is held in memory after read_stac()
  expect_null(attr(on_disk, "stac_items"))

  expect_setequal(
    result_ids(search_items(on_disk, base_path = dir)),
    c("a1", "a2", "b1")
  )
  # the far-away collection is pruned by its extent before its items are read
  expect_setequal(
    result_ids(search_items(on_disk, base_path = dir, bbox = c(49, 49, 51, 51))),
    "b1"
  )
  expect_setequal(
    result_ids(search_items(on_disk, base_path = dir, datetime = "2021-06-01T00:00:00Z")),
    "a2"
  )
  expect_setequal(
    result_ids(search_items(on_disk, base_path = dir, collections = "col-a")),
    c("a1", "a2")
  )
})

test_that("search_items without resolve does not read from disk", {
  catalog <- search_test_catalog()
  dir <- withr::local_tempdir()
  write_stac(catalog, dir, catalog_type = "self-contained", overwrite = TRUE)
  on_disk <- read_stac(file.path(dir, "catalog.json"))

  expect_length(search_items(on_disk, resolve = FALSE, base_path = dir), 0L)
})

test_that("search_items rejects non-STAC input", {
  expect_error(search_items(list(a = 1)), "stac_catalog")
  expect_error(search_items("catalog.json"), "stac_catalog")
})
