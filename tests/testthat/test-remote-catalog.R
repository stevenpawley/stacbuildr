# Integration test against a real, remotely served static STAC catalog: the
# example catalog in the radiantearth/stac-spec repository, read over HTTP.
# These tests need network access, so they skip offline and on CRAN.

skip_if_remote_unavailable <- function() {
  skip_on_cran()
  skip_if_not_installed("curl")
  skip_if_offline()
}

# The stac-spec examples catalog: a root Catalog with three child Collections
# and one collectionless Item (which shares its id with an item inside a
# child collection, so the tree holds two unique item ids).
remote_catalog_url <- paste0(
  "https://raw.githubusercontent.com/radiantearth/stac-spec/master/",
  "examples/catalog.json"
)

test_that("read_stac reads a static catalog over HTTP and it validates", {
  skip_if_remote_unavailable()
  catalog <- read_stac(remote_catalog_url)
  expect_s3_class(catalog, "stac_catalog")
  expect_equal(catalog$id, "examples")
  expect_true(validate_stac(catalog)$valid)
})

test_that("search_items walks and filters a remote static catalog over HTTP", {
  skip_if_remote_unavailable()
  catalog <- read_stac(remote_catalog_url)

  # no filters: every item in the tree, read from their item links over HTTP
  all <- search_items(catalog)
  expect_s3_class(all, "stac_items")
  expect_true(all(vapply(all, inherits, logical(1), what = "stac_item")))
  expect_setequal(names(all), c("proj-example", "CS3-20160503_132131_08"))

  # bbox filters: proj-example is in Russia (~148E, 60N), CS3... is in
  # San Francisco (~-122.5, 37.5)
  russia <- search_items(catalog, bbox = c(148, 59.5, 152.6, 60.7))
  expect_setequal(names(russia), "proj-example")
  sf_bay <- search_items(catalog, bbox = c(-122.6, 37.4, -122.2, 37.7))
  expect_setequal(names(sf_bay), "CS3-20160503_132131_08")

  # every bbox match genuinely intersects the query box
  q <- c(-122.6, 37.4, -122.2, 37.7)
  expect_true(all(vapply(
    sf_bay,
    function(i) stacbuildr:::bbox_overlaps(i$bbox[1:4], q),
    logical(1)
  )))

  # a bbox matching nothing prunes every subtree by collection extent
  expect_length(search_items(catalog, bbox = c(0, 0, 1, 1)), 0L)

  # datetime instant finds the 2018 proj-example scene
  dt <- search_items(catalog, datetime = "2018-10-01T01:08:32Z")
  expect_true("proj-example" %in% names(dt))

  # ids and collections filters
  expect_setequal(
    names(search_items(catalog, ids = "proj-example")),
    "proj-example"
  )
  expect_setequal(
    names(search_items(catalog, collections = "landsat-8-l1")),
    "proj-example"
  )

  # the sf variant works over HTTP too and agrees with search_items
  sf_res <- search_items_sf(catalog, bbox = c(148, 59.5, 152.6, 60.7))
  expect_s3_class(sf_res, "sf")
  expect_equal(nrow(sf_res), length(russia))
  expect_equal(sf::st_crs(sf_res)$epsg, 4326)
})

test_that("a remote search result can be published as a local subset catalog", {
  skip_if_remote_unavailable()
  catalog <- read_stac(remote_catalog_url)
  subset <- search_items(catalog, bbox = c(-122.6, 37.4, -122.2, 37.7))

  collection <- collection_from_items(
    subset,
    id = "sf-subset",
    description = "Example subset published from a remote static catalog",
    license = "CC0-1.0"
  )
  expect_true(validate_stac(collection)$valid)

  dir <- withr::local_tempdir()
  write_stac(collection, dir, catalog_type = "self-contained", overwrite = TRUE)

  written <- read_stac(file.path(dir, "collection.json"))
  expect_true(validate_stac(written)$valid)
  expect_setequal(result_ids(search_items(written)), names(subset))
})
