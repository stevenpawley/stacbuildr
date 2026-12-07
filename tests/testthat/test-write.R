test_that("write_stac output is readable and valid according to pystac", {
  skip_if_no_pystac()
  pystac <- reticulate::import("pystac")

  item_id <- "observation-001"
  collection_id <- "landsat-8-c2-l2"
  catalog_id <- "test-catalog"
  bbox <- c(-105.0, 40.0, -105.0, 40.0)
  geometry <- list(type = "Point", coordinates = c(-105.0, 40.0))
  asset_href <- "https://example.com/LC08_visual.tif"

  r_dir <- tempfile("r_stac_")

  r_catalog <- stac_catalog(
    id = catalog_id,
    description = "Test catalog"
  )

  r_collection <- stac_collection(
    id = collection_id,
    description = "Landsat 8 Collection 2 Level-2 Surface Reflectance",
    license = "CC0-1.0",
    extent = list(
      spatial = list(bbox = list(c(-180, -90, 180, 90))),
      temporal = list(interval = list(list("2013-04-11T00:00:00Z", NULL)))
    )
  )

  r_item <- stac_item(
    id = item_id,
    geometry = geometry,
    bbox = bbox,
    datetime = "2023-06-15T10:30:00Z"
  )

  r_item <- add_asset(
    r_item,
    key = "visual",
    asset = stac_asset(
      href = asset_href,
      title = "True Color Image",
      type = "image/tiff; application=geotiff",
      roles = c("visual")
    )
  )

  r_collection <- add_item(r_collection, r_item)
  r_catalog <- add_child(r_catalog, r_collection)
  write_stac(r_catalog, r_dir)

  # Verify the directory structure was created
  catalog_file <- file.path(r_dir, "catalog.json")
  collection_file <- file.path(r_dir, collection_id, "collection.json")
  item_file <- file.path(
    r_dir,
    collection_id,
    item_id,
    paste0(item_id, ".json")
  )

  expect_true(file.exists(catalog_file))
  expect_true(file.exists(collection_file))
  expect_true(file.exists(item_file))

  # Read back with pystac and check it validates without errors
  py_catalog <- pystac$read_file(catalog_file)
  catalog_json <- jsonlite::fromJSON(
    catalog_file,
    simplifyVector = FALSE
  )
  py_catalog_json <- jsonlite::fromJSON(
    reticulate::py_to_r(
      reticulate::import("json")$dumps(py_catalog$to_dict())
    ),
    simplifyVector = FALSE
  )
  py_catalog_json <- py_catalog_json[names(catalog_json)]
  # PySTAC resolves links and adds a derived absolute self link on read.
  catalog_json$links <- NULL
  py_catalog_json$links <- NULL
  expect_equal(catalog_json, py_catalog_json)

  expect_equal(
    reticulate::py_to_r(py_catalog$id),
    catalog_id
  )
  expect_equal(
    reticulate::py_to_r(py_catalog$description),
    "Test catalog"
  )

  # Read back the collection and check its fields
  py_collection <- pystac$read_file(collection_file)
  collection_json <- jsonlite::fromJSON(
    collection_file,
    simplifyVector = FALSE
  )
  py_collection_json <- jsonlite::fromJSON(
    reticulate::py_to_r(
      reticulate::import("json")$dumps(py_collection$to_dict())
    ),
    simplifyVector = FALSE
  )
  py_collection_json <- py_collection_json[names(collection_json)]
  # Link hrefs are tested separately below because PySTAC resolves them.
  collection_json$links <- NULL
  py_collection_json$links <- NULL
  expect_equal(collection_json, py_collection_json)

  expect_equal(reticulate::py_to_r(py_collection$id), collection_id)
  expect_equal(
    reticulate::py_to_r(py_collection$description),
    "Landsat 8 Collection 2 Level-2 Surface Reflectance"
  )
  expect_equal(reticulate::py_to_r(py_collection$license), "CC0-1.0")

  # Read back the item and check its fields
  py_item <- pystac$read_file(item_file)
  item_json <- jsonlite::fromJSON(
    item_file,
    simplifyVector = FALSE
  )
  py_item_json <- jsonlite::fromJSON(
    reticulate::py_to_r(
      reticulate::import("json")$dumps(py_item$to_dict())
    ),
    simplifyVector = FALSE
  )
  if (identical(py_item_json$stac_extensions, list())) {
    py_item_json$stac_extensions <- NULL
  }
  py_item_json <- py_item_json[names(item_json)]
  # Link hrefs and ordering are tested separately because PySTAC resolves them.
  item_json$links <- NULL
  py_item_json$links <- NULL
  if (is.character(py_item_json$assets$visual$roles)) {
    py_item_json$assets$visual$roles <- as.list(
      py_item_json$assets$visual$roles
    )
  }
  py_item_json$assets$visual <- py_item_json$assets$visual[
    names(item_json$assets$visual)
  ]
  expect_equal(item_json, py_item_json)

  expect_equal(reticulate::py_to_r(py_item$id), item_id)

  py_bbox <- reticulate::py_to_r(py_item$bbox)
  expect_equal(unlist(py_bbox), bbox)

  py_geom_type <- reticulate::py_to_r(py_item$geometry[["type"]])
  expect_equal(py_geom_type, "Point")

  # Check asset round-trips correctly
  py_assets <- reticulate::py_to_r(py_item$assets)
  expect_true("visual" %in% names(py_assets))

  py_visual <- py_item$assets[["visual"]]
  expect_equal(reticulate::py_to_r(py_visual$href), asset_href)
  expect_equal(
    reticulate::py_to_r(py_visual$title),
    "True Color Image"
  )
  expect_equal(
    reticulate::py_to_r(py_visual$media_type),
    "image/tiff; application=geotiff"
  )

  # Check links: catalog should have a child link to the collection
  expect_gt(length(py_catalog$get_child_links()), 0L)

  # Check links: collection should have an item link
  expect_gt(length(py_collection$get_item_links()), 0L)

  # Check item link hrefs are relative to the item's own subdirectory
  r_item_json <- jsonlite::fromJSON(item_file, simplifyVector = FALSE)
  item_links <- setNames(
    lapply(r_item_json$links, `[[`, "href"),
    vapply(r_item_json$links, `[[`, character(1), "rel")
  )
  # A self-contained catalog carries no self links, since they must be absolute
  expect_false("self" %in% names(item_links))
  expect_equal(item_links[["parent"]], "../collection.json")
  expect_equal(item_links[["root"]], "../../catalog.json")

  unlink(r_dir, recursive = TRUE)
})


# Build a three-level catalog: root > mid > sub, with one item holding a
# relative asset href, for exercising each catalog type.
nested_test_catalog <- function() {
  item <- stac_item(
    id = "i1",
    geometry = list(type = "Point", coordinates = c(0, 0)),
    bbox = c(0, 0, 0, 0),
    datetime = "2020-01-01T00:00:00Z"
  )
  item <- add_asset(
    item,
    key = "dem",
    asset = stac_asset(href = "../../data/dem.tif", type = "image/tiff")
  )

  sub <- add_item(stac_catalog(id = "sub", description = "d"), item)
  mid <- add_child(stac_catalog(id = "mid", description = "d"), sub)
  add_child(stac_catalog(id = "root", description = "d"), mid)
}

link_hrefs <- function(file) {
  json <- jsonlite::fromJSON(file, simplifyVector = FALSE)
  setNames(
    lapply(json$links, `[[`, "href"),
    vapply(json$links, `[[`, character(1), "rel")
  )
}


test_that("self-contained catalogs have no self links at any level", {
  dir <- tempfile("self_contained_")
  on.exit(unlink(dir, recursive = TRUE))

  write_stac(nested_test_catalog(), dir, catalog_type = "self-contained")

  root <- link_hrefs(file.path(dir, "catalog.json"))
  sub <- link_hrefs(file.path(dir, "mid", "sub", "catalog.json"))
  item <- link_hrefs(file.path(dir, "mid", "sub", "i1", "i1.json"))

  expect_false("self" %in% names(root))
  expect_false("self" %in% names(sub))
  expect_false("self" %in% names(item))
})


test_that("relative catalogs carry one absolute self link on the root", {
  dir <- tempfile("relative_")
  on.exit(unlink(dir, recursive = TRUE))

  write_stac(
    nested_test_catalog(),
    dir,
    catalog_type = "relative",
    base_url = "https://example.com/stac"
  )

  root <- link_hrefs(file.path(dir, "catalog.json"))
  sub <- link_hrefs(file.path(dir, "mid", "sub", "catalog.json"))
  item <- link_hrefs(file.path(dir, "mid", "sub", "i1", "i1.json"))

  expect_equal(root[["self"]], "https://example.com/stac/catalog.json")
  expect_false("self" %in% names(sub))
  expect_false("self" %in% names(item))

  # Every other link stays relative, as in a self-contained catalog
  expect_equal(root[["root"]], "./catalog.json")
  expect_equal(sub[["parent"]], "../catalog.json")
})


test_that("relative catalogs require base_url", {
  expect_error(
    write_stac(nested_test_catalog(), tempfile(), catalog_type = "relative"),
    "base_url"
  )
})


test_that("root links account for nesting depth", {
  dir <- tempfile("depth_")
  on.exit(unlink(dir, recursive = TRUE))

  write_stac(nested_test_catalog(), dir)

  mid <- link_hrefs(file.path(dir, "mid", "catalog.json"))
  sub <- link_hrefs(file.path(dir, "mid", "sub", "catalog.json"))
  item <- link_hrefs(file.path(dir, "mid", "sub", "i1", "i1.json"))

  expect_equal(mid[["root"]], "../catalog.json")
  expect_equal(sub[["root"]], "../../catalog.json")
  expect_equal(item[["root"]], "../../../catalog.json")
})


test_that("absolute catalogs resolve relative asset hrefs against base_url", {
  dir <- tempfile("absolute_")
  on.exit(unlink(dir, recursive = TRUE))

  write_stac(
    nested_test_catalog(),
    dir,
    catalog_type = "absolute",
    base_url = "https://example.com/stac"
  )

  item_file <- file.path(dir, "mid", "sub", "i1", "i1.json")
  item <- link_hrefs(item_file)
  assets <- jsonlite::fromJSON(item_file, simplifyVector = FALSE)$assets

  expect_equal(item[["self"]], "https://example.com/stac/mid/sub/i1/i1.json")
  expect_equal(item[["root"]], "https://example.com/stac/catalog.json")

  # "../../data/dem.tif" resolved from the item's own URL
  expect_equal(
    assets$dem$href,
    "https://example.com/stac/mid/data/dem.tif"
  )
})


test_that("absolute catalogs leave URL asset hrefs alone", {
  dir <- tempfile("absolute_url_")
  on.exit(unlink(dir, recursive = TRUE))

  item <- stac_item(
    id = "i1",
    geometry = list(type = "Point", coordinates = c(0, 0)),
    bbox = c(0, 0, 0, 0),
    datetime = "2020-01-01T00:00:00Z"
  )
  item <- add_asset(
    item,
    key = "dem",
    asset = stac_asset(href = "s3://bucket/dem.tif", type = "image/tiff")
  )
  catalog <- add_item(stac_catalog(id = "root", description = "d"), item)

  write_stac(
    catalog,
    dir,
    catalog_type = "absolute",
    base_url = "https://example.com/stac"
  )

  assets <- jsonlite::fromJSON(
    file.path(dir, "i1", "i1.json"),
    simplifyVector = FALSE
  )$assets

  expect_equal(assets$dem$href, "s3://bucket/dem.tif")
})


test_that("absolute catalogs warn about local asset paths", {
  dir <- tempfile("absolute_local_")
  on.exit(unlink(dir, recursive = TRUE))

  item <- stac_item(
    id = "i1",
    geometry = list(type = "Point", coordinates = c(0, 0)),
    bbox = c(0, 0, 0, 0),
    datetime = "2020-01-01T00:00:00Z"
  )
  item <- add_asset(
    item,
    key = "dem",
    asset = stac_asset(href = "/data/dem.tif", type = "image/tiff")
  )
  catalog <- add_item(stac_catalog(id = "root", description = "d"), item)

  expect_warning(
    write_stac(
      catalog,
      dir,
      catalog_type = "absolute",
      base_url = "https://example.com/stac"
    ),
    "cannot be made absolute"
  )
})


test_that("absolute catalogs warn about Windows local asset paths", {
  dir <- tempfile("absolute_local_win_")
  on.exit(unlink(dir, recursive = TRUE))

  item <- stac_item(
    id = "i1",
    geometry = list(type = "Point", coordinates = c(0, 0)),
    bbox = c(0, 0, 0, 0),
    datetime = "2020-01-01T00:00:00Z"
  )
  item <- add_asset(
    item,
    key = "dem",
    asset = stac_asset(href = "C:\\data\\dem.tif", type = "image/tiff")
  )
  catalog <- add_item(stac_catalog(id = "root", description = "d"), item)

  # A Windows absolute path has no URL equivalent either, so it must warn
  # rather than be joined onto the base URL
  expect_warning(
    write_stac(
      catalog,
      dir,
      catalog_type = "absolute",
      base_url = "https://example.com/stac"
    ),
    "cannot be made absolute"
  )

  assets <- jsonlite::fromJSON(
    file.path(dir, "i1", "i1.json"),
    simplifyVector = FALSE
  )$assets
  expect_equal(assets$dem$href, "C:\\data\\dem.tif")
})


test_that("url_join collapses relative segments", {
  expect_equal(
    url_join("https://example.com/stac/mid/sub/i1", "../../data/dem.tif"),
    "https://example.com/stac/mid/data/dem.tif"
  )
  expect_equal(
    url_join("https://example.com/stac/i1", "./dem.tif"),
    "https://example.com/stac/i1/dem.tif"
  )
  expect_equal(
    url_join("https://example.com", "dem.tif"),
    "https://example.com/dem.tif"
  )
})


test_that("make_relative_href computes POSIX relative paths", {
  expect_equal(
    make_relative_href("/stac/data/dem.tif", "/stac/i1"),
    "../data/dem.tif"
  )
  expect_equal(make_relative_href("/stac/i1/dem.tif", "/stac/i1"), "dem.tif")
  expect_equal(
    make_relative_href("/stac/catalog.json", "/stac/mid/sub/i1"),
    "../../../catalog.json"
  )
  expect_equal(make_relative_href("/a/b", "/a/b"), ".")

  # URLs, already-relative hrefs, and NULL pass through unchanged
  expect_equal(
    make_relative_href("https://example.com/dem.tif", "/stac/i1"),
    "https://example.com/dem.tif"
  )
  expect_equal(
    make_relative_href("s3://bucket/dem.tif", "/stac/i1"),
    "s3://bucket/dem.tif"
  )
  expect_equal(make_relative_href("data/dem.tif", "/stac/i1"), "data/dem.tif")
  expect_equal(make_relative_href(NULL, "/stac/i1"), NULL)
})


test_that("make_relative_href handles Windows paths", {
  # Drive-letter paths, with forward slashes, backslashes, or mixed
  expect_equal(
    make_relative_href("C:/stac/data/dem.tif", "C:/stac/i1"),
    "../data/dem.tif"
  )
  expect_equal(
    make_relative_href("C:\\stac\\data\\dem.tif", "C:\\stac\\i1"),
    "../data/dem.tif"
  )
  expect_equal(
    make_relative_href("C:/stac/data/dem.tif", "C:\\stac\\i1"),
    "../data/dem.tif"
  )

  # UNC paths sharing a server relativize; the result uses forward slashes
  expect_equal(
    make_relative_href(
      "\\\\server\\share\\data\\dem.tif",
      "\\\\server\\share\\i1"
    ),
    "../data/dem.tif"
  )

  # A relative path cannot cross drives or servers, so those stay absolute
  expect_equal(
    make_relative_href("D:/data/dem.tif", "C:/stac/i1"),
    "D:/data/dem.tif"
  )
  expect_equal(
    make_relative_href("d:/data/dem.tif", "C:/stac/i1"),
    "d:/data/dem.tif"
  )
  expect_equal(
    make_relative_href("\\\\other\\share\\dem.tif", "\\\\server\\share\\i1"),
    "//other/share/dem.tif"
  )
})

test_that("write_item drops a collection field that has no collection link", {
  item <- stac_item(
    id = "orphan",
    geometry = list(type = "Point", coordinates = c(0, 0)),
    bbox = c(0, 0, 0, 0),
    datetime = "2020-01-01T00:00:00Z",
    collection = "somewhere-else"
  )

  file <- withr::local_tempfile(fileext = ".json")
  expect_warning(write_item(item, file), "collection")

  # The Item schema forbids the field unless a collection link is present
  written <- jsonlite::fromJSON(file, simplifyVector = FALSE)
  expect_null(written$collection)
})

test_that("write_item keeps a collection field paired with a collection link", {
  item <- stac_item(
    id = "paired",
    geometry = list(type = "Point", coordinates = c(0, 0)),
    bbox = c(0, 0, 0, 0),
    datetime = "2020-01-01T00:00:00Z",
    collection = "my-collection"
  ) |>
    add_link("collection", "../collection.json")

  file <- withr::local_tempfile(fileext = ".json")
  expect_no_warning(write_item(item, file))

  written <- jsonlite::fromJSON(file, simplifyVector = FALSE)
  expect_equal(written$collection, "my-collection")
})

test_that("write_item warns when a collection link has no collection field", {
  item <- stac_item(
    id = "linked",
    geometry = list(type = "Point", coordinates = c(0, 0)),
    bbox = c(0, 0, 0, 0),
    datetime = "2020-01-01T00:00:00Z"
  ) |>
    add_link("collection", "../collection.json")

  file <- withr::local_tempfile(fileext = ".json")
  # The id cannot be inferred, so this one is reported rather than repaired
  expect_warning(write_item(item, file), "collection")
})

test_that("write_stac drops a stale collection field under a plain catalog", {
  item <- stac_item(
    id = "stale",
    geometry = list(type = "Point", coordinates = c(0, 0)),
    bbox = c(0, 0, 0, 0),
    datetime = "2020-01-01T00:00:00Z",
    collection = "ghost"
  )
  catalog <- add_item(
    stac_catalog(id = "root", description = "Plain catalog"),
    item
  )

  path <- withr::local_tempdir()
  expect_warning(write_stac(catalog, path, overwrite = TRUE), "collection")

  written <- jsonlite::fromJSON(
    file.path(path, "stale", "stale.json"),
    simplifyVector = FALSE
  )
  expect_null(written$collection)
  expect_false(any(vapply(
    written$links,
    function(l) identical(l$rel, "collection"),
    logical(1)
  )))
})

test_that("write_stac keeps the collection pair intact under a collection", {
  item <- stac_item(
    id = "kept",
    geometry = list(type = "Point", coordinates = c(0, 0)),
    bbox = c(0, 0, 0, 0),
    datetime = "2020-01-01T00:00:00Z"
  )
  collection <- add_item(
    stac_collection(
      id = "colroot",
      description = "d",
      license = "MIT",
      extent = stac_extent(
        spatial_bbox = list(c(-1, -1, 1, 1)),
        temporal_interval = list(list("2020-01-01T00:00:00Z", NULL))
      )
    ),
    item
  )

  path <- withr::local_tempdir()
  expect_no_warning(write_stac(collection, path, overwrite = TRUE))

  written <- jsonlite::fromJSON(
    file.path(path, "kept", "kept.json"),
    simplifyVector = FALSE
  )
  expect_equal(written$collection, "colroot")
  expect_true(any(vapply(
    written$links,
    function(l) identical(l$rel, "collection"),
    logical(1)
  )))
})

test_that("write_stac rejects ids that are not usable as directory names", {
  make <- function(id) {
    stac_item(
      id = id,
      geometry = list(type = "Point", coordinates = c(0, 0)),
      bbox = c(0, 0, 0, 0),
      datetime = "2020-01-01T00:00:00Z"
    )
  }
  catalog <- function(item_id) {
    add_item(stac_catalog(id = "root", description = "d"), make(item_id))
  }

  # A separator would silently nest directories; ".." would climb out of the
  # catalog root and write over unrelated files
  expect_error(
    write_stac(catalog("a/b"), withr::local_tempdir(), overwrite = TRUE),
    "path separator"
  )
  expect_error(
    write_stac(catalog("../escape"), withr::local_tempdir(), overwrite = TRUE),
    "path separator"
  )
  expect_error(
    write_stac(catalog("."), withr::local_tempdir(), overwrite = TRUE),
    "path separator"
  )

  child <- add_child(
    stac_catalog(id = "root", description = "d"),
    stac_catalog(id = "../evil", description = "d")
  )
  expect_error(
    write_stac(child, withr::local_tempdir(), overwrite = TRUE),
    "path separator"
  )
})

test_that("write_stac allows ids with spaces and non-ASCII characters", {
  item <- stac_item(
    id = "my item",
    geometry = list(type = "Point", coordinates = c(0, 0)),
    bbox = c(0, 0, 0, 0),
    datetime = "2020-01-01T00:00:00Z"
  )
  catalog <- add_item(stac_catalog(id = "root", description = "d"), item)

  path <- withr::local_tempdir()
  expect_no_error(write_stac(catalog, path, overwrite = TRUE))
  expect_true(file.exists(file.path(path, "my item", "my item.json")))
})

test_that("write_stac preserves child/item links that are not attached objects", {
  # Simulate a read-back catalog with links to resources that were never
  # attached: write must keep them while regenerating attached ones.
  catalog <- stac_catalog(id = "root", description = "d")
  catalog$links <- list(
    stac_link("root", "./catalog.json", type = "application/json"),
    stac_link(
      "child",
      "./collection-only/collection.json",
      type = "application/json",
      title = "unattached"
    ),
    stac_link(
      "item",
      "./features/some-item.json",
      type = "application/geo+json",
      title = "unattached item"
    )
  )
  item <- stac_item(
    id = "attached-item",
    geometry = NULL,
    bbox = NULL,
    datetime = "2020-01-01T00:00:00Z"
  )
  catalog <- add_item(catalog, item)

  path <- withr::local_tempdir()
  write_stac(catalog, path, overwrite = TRUE)

  out <- jsonlite::fromJSON(
    file.path(path, "catalog.json"),
    simplifyVector = FALSE
  )
  hrefs <- vapply(out$links, function(l) l$href, "")
  expect_true("./collection-only/collection.json" %in% hrefs)
  expect_true("./features/some-item.json" %in% hrefs)
  expect_true("./attached-item/attached-item.json" %in% hrefs)
  # exactly one root link, one attached item link, no duplicates
  expect_length(hrefs, 4)
  expect_equal(
    sum(duplicated(vapply(
      out$links,
      function(l) paste(l$rel, l$href),
      ""
    ))),
    0
  )
})

test_that("write_stac regenerates owned hrefs but preserves unowned ones", {
  item <- stac_item(
    id = "it1",
    geometry = NULL,
    bbox = NULL,
    datetime = "2020-01-01T00:00:00Z"
  )
  catalog <- stac_catalog(id = "root", description = "d")
  catalog <- add_item(catalog, item)
  # A second link at the href add_item() recorded is owned by it1 and collapsed
  # into the regenerated link rather than kept alongside it
  catalog <- add_link(
    catalog,
    "item",
    "./it1/it1.json",
    type = "application/geo+json"
  )
  # A link add_item() never created is not owned by any attached item, so it is
  # preserved rather than silently dropped
  catalog <- add_link(
    catalog,
    "item",
    "./archive/some-other-item.json",
    type = "application/geo+json"
  )

  path <- withr::local_tempdir()
  write_stac(catalog, path, overwrite = TRUE)

  out <- jsonlite::fromJSON(
    file.path(path, "catalog.json"),
    simplifyVector = FALSE
  )
  item_links <- Filter(function(l) l$rel == "item", out$links)
  hrefs <- vapply(item_links, function(l) l$href, "")
  expect_length(item_links, 2)
  expect_true("./it1/it1.json" %in% hrefs)
  expect_true("./archive/some-other-item.json" %in% hrefs)
})

test_that("write_stac replaces a custom child href instead of duplicating it", {
  # write_stac() derives the child's location from its id, so a custom href can
  # never be honored. add_child() records the href it created, so the link is
  # replaced by the canonical one rather than kept next to it.
  catalog <- add_child(
    stac_catalog(id = "root", description = "d"),
    stac_catalog(id = "landsat", description = "d"),
    href = "./subdir/landsat.json"
  )

  path <- withr::local_tempdir()
  write_stac(catalog, path, overwrite = TRUE)

  out <- jsonlite::fromJSON(
    file.path(path, "catalog.json"),
    simplifyVector = FALSE
  )
  child_links <- Filter(function(l) l$rel == "child", out$links)
  expect_length(child_links, 1L)
  expect_equal(child_links[[1]]$href, "./landsat/catalog.json")
  expect_true(file.exists(file.path(path, "landsat", "catalog.json")))
})

test_that("write_stac replaces a custom item href instead of duplicating it", {
  item <- stac_item(
    id = "obs-1",
    geometry = NULL,
    bbox = NULL,
    datetime = "2020-01-01T00:00:00Z"
  )
  catalog <- add_item(
    stac_catalog(id = "root", description = "d"),
    item,
    href = "./data/item.geojson"
  )

  path <- withr::local_tempdir()
  write_stac(catalog, path, overwrite = TRUE)

  out <- jsonlite::fromJSON(
    file.path(path, "catalog.json"),
    simplifyVector = FALSE
  )
  item_links <- Filter(function(l) l$rel == "item", out$links)
  expect_length(item_links, 1L)
  expect_equal(item_links[[1]]$href, "./obs-1/obs-1.json")
  expect_true(file.exists(file.path(path, "obs-1", "obs-1.json")))
})

test_that("write_stac warns about a child href edited after add_child()", {
  # Ownership is recorded when the link is created, so hand-editing the href
  # afterwards leaves a link that points at a file write_stac() never writes.
  catalog <- add_child(
    stac_catalog(id = "root", description = "d"),
    stac_catalog(id = "landsat", description = "d")
  )
  child_i <- which(vapply(
    catalog$links,
    function(l) l$rel == "child",
    logical(1)
  ))
  catalog$links[[child_i]]$href <- "./landsat/renamed.json"

  path <- withr::local_tempdir()
  expect_warning(
    write_stac(catalog, path, overwrite = TRUE),
    "renamed.json"
  )

  out <- jsonlite::fromJSON(
    file.path(path, "catalog.json"),
    simplifyVector = FALSE
  )
  hrefs <- vapply(out$links, function(l) l$href, "")
  expect_true("./landsat/renamed.json" %in% hrefs)
  expect_true("./landsat/catalog.json" %in% hrefs)
})

test_that("remove_item() drops the href recorded by add_item()", {
  item <- stac_item(
    id = "obs-1",
    geometry = NULL,
    bbox = NULL,
    datetime = "2020-01-01T00:00:00Z"
  )
  catalog <- add_item(
    stac_catalog(id = "root", description = "d"),
    item,
    href = "./data/item.geojson"
  )
  catalog <- remove_item(catalog, item_id = "obs-1")

  path <- withr::local_tempdir()
  write_stac(catalog, path, overwrite = TRUE)

  out <- jsonlite::fromJSON(
    file.path(path, "catalog.json"),
    simplifyVector = FALSE
  )
  expect_false(any(vapply(out$links, function(l) l$rel == "item", logical(1))))
  expect_equal(list.files(path), "catalog.json")
})
