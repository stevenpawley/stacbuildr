test_that("read_stac loads a nested tree and retains its original links", {
  dir <- withr::local_tempdir()
  dir.create(file.path(dir, "nested"))
  dir.create(file.path(dir, "scenes"))
  dir.create(file.path(dir, "items"))

  item <- stac_item(
    id = "scene",
    geometry = NULL,
    datetime = "2023-01-01T00:00:00Z",
    collection = "collection"
  ) |>
    add_link("collection", "../scenes/collection-file.json")
  root_item <- stac_item(
    id = "root-item",
    geometry = NULL,
    datetime = "2023-01-01T00:00:00Z"
  )
  collection <- stac_collection(
    id = "collection",
    description = "d",
    license = "CC0-1.0",
    extent = stac_extent(
      spatial_bbox = list(c(0, 0, 1, 1)),
      temporal_interval = list(list("2023-01-01T00:00:00Z", NULL))
    )
  ) |>
    add_link("item", "../items/unusual.json") |>
    add_link("parent", "../nested/other.json")
  child <- stac_catalog(id = "child", description = "d") |>
    add_link("child", "../scenes/collection-file.json")
  root <- stac_catalog(id = "root", description = "d") |>
    add_link("child", "./nested/other.json") |>
    add_link("item", file.path(dir, "items", "root-item.json")) |>
    add_link("root", "./root.json")
  write_item(item, file.path(dir, "items", "unusual.json"))
  write_item(root_item, file.path(dir, "items", "root-item.json"))
  write_catalog(collection, file.path(dir, "scenes", "collection-file.json"))
  write_catalog(child, file.path(dir, "nested", "other.json"))
  write_catalog(root, file.path(dir, "root.json"))

  restored <- read_stac(file.path(dir, "root.json"))
  restored_child <- get_children(restored)[["child"]]
  restored_collection <- get_children(restored_child)[["collection"]]
  expect_s3_class(restored_collection, "stac_collection")
  expect_identical(get_items(restored)[[1]]$id, "root-item")
  expect_identical(restored_collection[["scene"]]$id, "scene")
  expect_identical(as.data.frame(restored_collection)$id, "scene")
  expect_identical(restored$links[[1]]$href, "./nested/other.json")

  destination <- file.path(dir, "rewritten")
  suppressMessages(write_stac(restored, destination))
  rewritten <- read_stac(file.path(destination, "catalog.json"))
  expect_length(Filter(function(x) x$rel == "child", rewritten$links), 1L)
  expect_length(Filter(function(x) x$rel == "item", rewritten$links), 1L)
  expect_identical(
    get_children(get_children(rewritten)[["child"]])[["collection"]][[
      "scene"
    ]]$id,
    "scene"
  )

  removed <- remove_item(restored_collection, item_id = "scene")
  expect_length(get_items(removed), 0L)
  expect_length(Filter(function(x) x$rel == "item", removed$links), 0L)
  removed <- remove_item(restored_collection, href = "../items/unusual.json")
  expect_length(get_items(removed), 0L)
})

test_that("single-file reads leave links unresolved", {
  dir <- withr::local_tempdir()
  catalog <- stac_catalog(id = "root", description = "d") |>
    add_link("child", "missing.json")
  path <- file.path(dir, "root.json")
  write_catalog(catalog, path)

  restored <- read_stac(path, recursive = FALSE)
  expect_null(get_children(restored))
  expect_identical(restored$links[[1]]$href, "missing.json")
})

test_that("removing loaded items uses IDs rather than other item filenames", {
  dir <- withr::local_tempdir()
  item_a <- stac_item(
    id = "a",
    geometry = NULL,
    datetime = "2023-01-01T00:00:00Z"
  )
  item_b <- stac_item(
    id = "b",
    geometry = NULL,
    datetime = "2023-01-01T00:00:00Z"
  )
  root <- stac_catalog(id = "root", description = "d") |>
    add_link("item", "b.json") |>
    add_link("item", "unusual.json")
  write_item(item_a, file.path(dir, "b.json"))
  write_item(item_b, file.path(dir, "unusual.json"))
  write_catalog(root, file.path(dir, "root.json"))

  restored <- read_stac(file.path(dir, "root.json"))
  removed <- remove_item(restored, item_id = "b")
  expect_identical(
    vapply(get_items(removed), function(x) x$id, character(1)),
    "a"
  )
  expect_identical(get_item_links(removed)[[1]]$href, "b.json")

  replaced <- add_item(removed, item_b)
  destination <- file.path(dir, "rewritten")
  suppressMessages(write_stac(replaced, destination))
  rewritten <- read_stac(file.path(destination, "catalog.json"))
  expect_identical(
    sort(vapply(get_items(rewritten), function(x) x$id, character(1))),
    c("a", "b")
  )
  expect_length(get_item_links(rewritten), 2L)
})

test_that("recursive reads report incomplete or invalid trees", {
  dir <- withr::local_tempdir()
  withr::local_dir(dir)
  root <- stac_catalog(id = "root", description = "d")
  write_catalog(add_link(root, "child", "missing.json"), "root.json")
  expect_snapshot(error = TRUE, read_stac("root.json"))

  write_catalog(
    add_link(root, "child", "./root.json"),
    "root.json",
    overwrite = TRUE
  )
  expect_snapshot(error = TRUE, read_stac("root.json"))

  write_catalog(
    add_link(root, "item", "./root.json"),
    "root.json",
    overwrite = TRUE
  )
  expect_snapshot(error = TRUE, read_stac("root.json"))

  write_catalog(root, "other.json")
  write_catalog(
    add_link(root, "item", "other.json"),
    "root.json",
    overwrite = TRUE
  )
  expect_snapshot(error = TRUE, read_stac("root.json"))

  write_catalog(
    add_link(root, "child", "https://example.com/catalog.json"),
    "root.json",
    overwrite = TRUE
  )
  expect_snapshot(error = TRUE, read_stac("root.json"))

  write_catalog(root, "duplicate.json")
  duplicate <- root |>
    add_link("child", "other.json") |>
    add_link("child", "duplicate.json")
  write_catalog(duplicate, "root.json", overwrite = TRUE)
  expect_snapshot(error = TRUE, read_stac("root.json"))
})
