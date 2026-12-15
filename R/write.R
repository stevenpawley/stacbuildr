#' Writes a Catalog and its attached child Catalogs, Collections, and Items as a
#' directory tree of STAC JSON files.
#'
#' @param catalog A STAC Catalog or Collection object created with
#'   `stac_catalog()` or `stac_collection()`.
#' @param path (character, required) Root directory path where the catalog
#'   should be written. Will be created if it doesn't exist.
#' @param catalog_type (character, optional) Link layout:
#'   - `"self-contained"` uses relative links without `self` links. This makes
#'     the catalog portable because `self` has to refer to an absolute file
#'     path;
#'   - `"relative"`  adds an absolute `self` link to the root. Identical to
#'     `"self-contained"` except the root catalog gets one absolute `self` link
#'     built from the `base_url`;
#'   - `"absolute"` uses absolute URLs throughout. This is where every link is a
#'     full URL starting at `base_url`. Remote clients need absolute.
#'   The latter two require `base_url`. Default is `"self-contained"`.
#' @param overwrite (logical, optional) If `TRUE`, overwrites existing files. If
#'   `FALSE`, throws an error if files already exist. Default is `FALSE`.
#' @param pretty (logical, optional) If `TRUE`, writes formatted JSON with
#'   indentation. If `FALSE`, writes compact JSON. Default is `TRUE`.
#' @param base_url (character, optional) Base URL identifying where the catalog
#'   is published, for example `"https://example.com/stac"`. Required when
#'   `catalog_type` is `"relative"` or `"absolute"`; ignored otherwise.
#'
#' @details
#' ## Attached objects and links
#' A Catalog's `links` property contains links to child catalogs and Items, not
#' the objects themselves. Complete objects attached by [add_child()] and
#' [add_item()] are retained internally and written recursively. Structural
#' links are regenerated for `catalog_type` and the output layout, so custom
#' child or Item hrefs already in the catalog are not preserved.
#'
#' `write_stac()` writes JSON only; it does not copy or move asset files.
#' Relative asset hrefs are interpreted relative to the new Item location and
#' may no longer point to the original assets when a loaded tree is rewritten.
#' Adjust the hrefs or arrange the asset files for the new layout before
#' writing. See `vignette("stac-catalog")` for the complete writing model,
#' directory layout, asset handling, and catalog-type comparison.
#'
#' @return Invisibly returns the path where the catalog was written.
#'
#' @references
#' STAC best practices, [Use of links](https://github.com/radiantearth/stac-spec/blob/v1.1.0/best-practices.md#use-of-links), # nolint
#' which defines the self-contained, relative published and absolute published
#' layouts. See <https://stacspec.org/> for the specification as a whole.
#'
#' @seealso
#' * [write_catalog()] for writing a single catalog/collection file
#' * [write_item()] for writing a single item file
#' * [read_stac()] for reading STAC catalogs from disk
#' * [add_child()] for adding child catalogs with automatic storage
#' * [add_item()] for adding items with automatic storage
#'
#' @examples
#' \dontrun{
#' catalog <- stac_catalog(
#'   id = "my-catalog",
#'   description = "Example STAC catalog"
#' )
#'
#' write_stac(catalog, "output/stac")
#'
#' write_stac(
#'   catalog,
#'   "output/absolute-stac",
#'   catalog_type = "absolute",
#'   base_url = "https://example.com/stac"
#' )
#' }
#'
#' @export
write_stac <- function(
  catalog,
  path,
  catalog_type = c("self-contained", "relative", "absolute"),
  overwrite = FALSE,
  pretty = TRUE,
  base_url = NULL
) {
  # Basic checks
  if (!inherits(catalog, "stac_catalog")) {
    cli::cli_abort("'catalog' must be a stac_catalog or stac_collection object")
  }

  catalog_type <- match.arg(catalog_type)

  if (catalog_type %in% c("absolute", "relative") && is.null(base_url)) {
    detail <- if (catalog_type == "relative") {
      paste(
        "A relative catalog carries an absolute self link on its root,",
        "which needs the published location."
      )
    } else {
      "An absolute catalog builds every link from the published location."
    }
    cli::cli_abort(c(
      paste(
        "{.arg base_url} is required when {.arg catalog_type}",
        "is {.val {catalog_type}}."
      ),
      i = detail,
      `>` = paste(
        "Use {.code catalog_type = \"self-contained\"}",
        "for a portable catalog with no published location."
      )
    ))
  }

  preflight_stac_output(catalog, path, overwrite)

  if (!dir.exists(path)) {
    dir.create(path, recursive = TRUE)
  }

  # Recursively write the catalog
  write_catalog_recursive(
    catalog,
    path,
    catalog_type,
    base_url,
    overwrite,
    pretty,
    is_root = TRUE,
    parent_href = NULL
  )

  cli::cli_alert_success("STAC catalog written to {.file {path}}")
  invisible(path)
}


# Convert a STAC object to JSON using the package's single serialization
# policy. Keeping these options in one place ensures standalone writers,
# recursive writes, and schema validation all inspect the same representation.
stac_to_json <- function(x, pretty = FALSE) {
  x <- strip_stored_objects(x)

  if (inherits(x, "stac_object")) {
    x <- as.list(x)
  }

  jsonlite::toJSON(
    x,
    auto_unbox = TRUE,
    pretty = pretty,
    null = "null",
    # I() makes this 15 significant digits, so doubles serialise at their
    # shortest round-trip form (54.34, not 54.340000000000003) while small
    # values like 2.75e-5 keep full precision
    digits = I(15)
  )
}


#' Write a Single STAC Catalog or Collection File
#'
#' @description
#' Writes a single STAC Catalog or Collection to a JSON file. Unlike
#' `write_stac()`, this does not recursively write children or items, and does
#' not include the stored child/item objects in the output (only the links).
#'
#' @param catalog A STAC Catalog or Collection object.
#' @param file (character, required) Path to the output JSON file.
#' @param overwrite (logical, optional) If `TRUE`, overwrites existing file.
#'   Default is `FALSE`.
#' @param pretty (logical, optional) If `TRUE`, writes formatted JSON. Default
#'   is `TRUE`.
#'
#' @return Invisibly returns the file path.
#'
#' @examples
#' \dontrun{
#' catalog <- stac_catalog(
#'   id = "my-catalog",
#'   description = "Example catalog"
#' )
#'
#' write_catalog(catalog, "catalog.json")
#' }
#'
#' @export
write_catalog <- function(catalog, file, overwrite = FALSE, pretty = TRUE) {
  if (!inherits(catalog, "stac_catalog")) {
    cli::cli_abort("'catalog' must be a stac_catalog or stac_collection object")
  }
  if (file.exists(file) && !overwrite) {
    cli::cli_abort(
      "File '{file}' already exists. Use overwrite = TRUE to replace."
    )
  }
  dir.create(dirname(file), recursive = TRUE, showWarnings = FALSE)
  writeLines(stac_to_json(catalog, pretty = pretty), file)
  invisible(file)
}


#' Write a Single STAC Item File
#'
#' @description
#' Writes a single STAC Item to a JSON file.
#'
#' @param item A STAC Item object created with `stac_item()`.
#' @param file (character, required) Path to the output JSON file.
#' @param overwrite (logical, optional) If `TRUE`, overwrites existing file.
#'   Default is `FALSE`.
#' @param pretty (logical, optional) If `TRUE`, writes formatted JSON. Default
#'   is `TRUE`.
#'
#' @return Invisibly returns the file path.
#'
#' @examples
#' \dontrun{
#' item <- stac_item(
#'   id = "my-item",
#'   geometry = list(type = "Point", coordinates = c(-105, 40)),
#'   bbox = c(-105, 40, -105, 40),
#'   datetime = "2023-01-01T00:00:00Z"
#' )
#'
#' write_item(item, "items/my-item.json")
#' }
#'
#' @export
write_item <- function(item, file, overwrite = FALSE, pretty = TRUE) {
  if (!inherits(item, "stac_item")) {
    cli::cli_abort("'item' must be a stac_item object")
  }
  item <- reconcile_item_collection(item)
  if (file.exists(file) && !overwrite) {
    cli::cli_abort(
      "File '{file}' already exists. Use overwrite = TRUE to replace."
    )
  }
  dir.create(dirname(file), recursive = TRUE, showWarnings = FALSE)
  writeLines(stac_to_json(item, pretty = pretty), file)
  invisible(file)
}


# Check that an id can serve as a single directory name.
#
# write_stac() lays a catalog out by id, giving each child and item its own
# directory. An id holding a path separator would silently nest extra
# directories, and one containing ".." would climb out of the catalog root
# altogether and write over unrelated files. STAC itself puts almost no
# constraint on ids (the schema asks only for a non-empty string), so this is
# a filesystem constraint and is enforced here, where an id becomes a path,
# rather than in the constructors.
#
# @keywords internal
check_path_segment <- function(id, what) {
  offending <- grepl("[/\\\\]", id) | id %in% c(".", "..")

  if (any(offending)) {
    cli::cli_abort(c(
      "Cannot write {what} with the id {.val {id[offending]}}.",
      "i" = "write_stac() uses the id as a directory name, so it cannot
             contain a path separator or be {.val .} or {.val ..}.",
      ">" = "Rename it before writing."
    ))
  }

  invisible(id)
}


stac_catalog_filename <- function(catalog) {
  if (inherits(catalog, "stac_collection")) {
    "collection.json"
  } else {
    "catalog.json"
  }
}


stac_item_filename <- function(id) {
  paste0(id, ".json")
}


# Check the entire layout before creating directories or opening any files.
# An Item and a child can share a directory, but each JSON needs its own path,
# and no JSON path can also serve as a directory.
preflight_stac_output <- function(catalog, path, overwrite) {
  rlang::check_string(path, allow_empty = FALSE)
  planned <- new.env(parent = emptyenv()) # nolint object_usage_linter
  checked_dirs <- new.env(parent = emptyenv()) # nolint object_usage_linter

  collision <- function(path, detail) {
    cli::cli_abort(
      c("STAC output path collision at {.file {path}}.", i = detail),
      class = "stac_write_path_collision"
    )
  }

  claim <- function(path, kind) {
    previous <- planned[[path]]
    if (!is.null(previous)) {
      if (kind != previous) {
        collision(
          path,
          "The tree needs this path as both a file and a directory."
        )
      }
      if (kind == "file") {
        collision(path, "Multiple STAC objects would be written to this file.")
      }
    }
    planned[[path]] <- kind
  }

  is_symlink <- function(path) {
    isTRUE(nzchar(Sys.readlink(path), keepNA = TRUE))
  }

  check_dir <- function(dir) {
    resolved <- checked_dirs[[dir]]
    if (!is.null(resolved)) {
      resolved
    } else {
      if (dir.exists(dir)) {
        resolved <- normalizePath(dir, winslash = "/", mustWork = TRUE)
      } else {
        parent <- dirname(dir)
        if (identical(parent, dir)) {
          collision(dir, "The output directory is not available.")
        }
        # Resolve the existing ancestor even when the output directory is new.
        segment <- basename(dir)
        parent <- check_dir(parent)
        resolved <- switch(
          segment,
          "." = parent,
          ".." = dirname(parent),
          file.path(parent, segment)
        )
        if (dir.exists(resolved)) {
          resolved <- normalizePath(resolved, winslash = "/", mustWork = TRUE)
        } else if (file.exists(resolved) || is_symlink(resolved)) {
          collision(
            dir,
            "An existing file or broken link blocks a required directory."
          )
        }
      }
      claim(resolved, "directory")
      checked_dirs[[dir]] <- resolved
      checked_dirs[[resolved]] <- resolved
      resolved
    }
  }

  check_file <- function(file) {
    if (dir.exists(file)) {
      collision(file, "An existing directory blocks a required JSON file.")
    }
    on_disk <- file.exists(file)
    if (!on_disk && is_symlink(file)) {
      collision(file, "A broken link blocks a required JSON file.")
    }

    resolved <- if (on_disk) {
      normalizePath(file, winslash = "/", mustWork = TRUE)
    } else {
      file
    }
    claim(resolved, "file")
    if (on_disk && !overwrite) {
      cli::cli_abort(
        "File '{file}' already exists. Use overwrite = TRUE to replace."
      )
    }
  }

  visit <- function(catalog, dir) {
    dir <- check_dir(dir)
    check_file(file.path(dir, stac_catalog_filename(catalog)))

    children <- attr(catalog, "stac_children")
    for (id in names(children)) {
      check_path_segment(id, "a child")
      visit(children[[id]], file.path(dir, id))
    }
    for (item in attr(catalog, "stac_items")) {
      check_path_segment(item$id, "an item")
      item_dir <- check_dir(file.path(dir, item$id))
      check_file(file.path(item_dir, stac_item_filename(item$id)))
    }
  }

  visit(catalog, path.expand(path))
}


#' Recursively Write Catalog Structure
#'
#' @description
#' Internal function to recursively write a catalog and all its children and
#' items. Retrieves stored child and item objects and writes them to the
#' appropriate locations.
#'
#' @noRd
write_catalog_recursive <- function(
  catalog,
  path,
  catalog_type,
  base_url,
  overwrite,
  pretty,
  is_root = FALSE,
  parent_href = NULL,
  root_href = NULL,
  depth = 0L,
  root_file = NULL,
  parent_title = NULL,
  root_title = NULL
) {
  catalog_file <- stac_catalog_filename(catalog)

  # The root_href is:
  # - base_url/catalog.json for absolute
  # - ./catalog.json for relative and self-contained
  if (is_root) {
    root_file <- catalog_file
    root_title <- catalog$title
    root_href <- if (catalog_type == "absolute") {
      paste0(strip_trailing_slashes(base_url), "/", catalog_file)
    } else {
      paste0("./", catalog_file)
    }
  } else if (catalog_type != "absolute") {
    # For non-absolute types, repeat ../ to reach the catalog root.
    root_href <- paste0(strrep("../", depth), root_file)
  }

  # Regenerates structure links
  # For each rel of type self, root, parent, it filters out those rel types and
  # re-adds them with the actual file path links
  catalog <- update_catalog_links(
    catalog,
    catalog_type,
    base_url,
    is_root,
    parent_href,
    root_href,
    parent_title = parent_title,
    root_title = root_title
  )

  # Recursion over children. For each attr(catalo, "stac_children") it creates
  # Child paths derive base URLs and parent hrefs from the filesystem layout.
  stored_children <- attr(catalog, "stac_children")
  stored_items <- attr(catalog, "stac_items")

  if (!is.null(stored_children) && length(stored_children) > 0) {
    for (child_id in names(stored_children)) {
      child <- stored_children[[child_id]]
      child_path <- file.path(path, child_id)
      if (!dir.exists(child_path)) {
        dir.create(child_path, recursive = TRUE)
      }

      child_base_url <- NULL
      if (catalog_type == "absolute" && !is.null(base_url)) {
        child_base_url <- paste0(strip_trailing_slashes(base_url), "/", child_id)
      }

      if (catalog_type == "absolute") {
        child_parent_href <- paste0(strip_trailing_slashes(base_url), "/", catalog_file)
      } else {
        child_parent_href <- paste0("../", catalog_file)
      }

      write_catalog_recursive(
        child,
        child_path,
        catalog_type,
        child_base_url,
        overwrite,
        pretty,
        is_root = FALSE,
        parent_href = child_parent_href,
        root_href = root_href,
        depth = depth +
          1L,
        root_file = root_file,
        parent_title = catalog$title,
        root_title = root_title
      )
    }
  }

  # Recursion over items
  # Each item gets its own directory at path/item_id/item_id.json
  # Links are rewritten
  if (!is.null(stored_items) && length(stored_items) > 0) {
    for (item in stored_items) {
      item_dir <- file.path(path, item$id)

      if (!dir.exists(item_dir)) {
        dir.create(item_dir, recursive = TRUE)
      }

      item_filename <- stac_item_filename(item$id)
      item_file <- file.path(item_dir, item_filename)
      if (catalog_type == "absolute") {
        item_base_url <- paste0(strip_trailing_slashes(base_url), "/", item$id)
        item <- update_item_links(
          item,
          paste0(item_base_url, "/", item_filename),
          paste0(
            strip_trailing_slashes(base_url),
            "/",
            catalog_file
          ),
          root_href,
          parent_is_collection = inherits(catalog, "stac_collection"),
          parent_title = catalog$title,
          root_title = root_title
        )
      } else {
        item <- update_item_links(
          item,
          NULL,
          paste0("../", catalog_file),
          paste0(
            strrep(
              "../",
              depth + 1L
            ),
            root_file
          ),
          parent_is_collection = inherits(catalog, "stac_collection"),
          parent_title = catalog$title,
          root_title = root_title
        )
      }

      if (catalog_type == "absolute") {
        item <- absolutize_asset_hrefs(item, item_base_url)
      } else {
        item <- relativize_asset_hrefs(item, item_dir)
      }
      write_item(item, item_file, overwrite = overwrite, pretty = pretty)
    }
  }

  # Finally, the catalog.json (or collection.json if the object is a collection)
  # file is written last
  catalog_filepath <- file.path(path, catalog_file)

  write_catalog(
    catalog,
    catalog_filepath,
    overwrite = overwrite,
    pretty = pretty
  )
  invisible(path)
}


#' Update Catalog Links for Filesystem Structure
#'
#' @description
#' Internal function to update links in a catalog to match the filesystem
#' structure.
#'
#' @noRd
update_catalog_links <- function(
  catalog,
  catalog_type,
  base_url = NULL,
  is_root = FALSE,
  parent_href = NULL,
  root_href = NULL,
  parent_title = NULL,
  root_title = NULL
) {
  catalog_file <- stac_catalog_filename(catalog)

  self_href <- if (
    catalog_type == "absolute" || (catalog_type == "relative" && is_root)
  ) {
    paste0(strip_trailing_slashes(base_url), "/", catalog_file)
  } else {
    NULL
  }

  # Replace the structural links; the parent link is only replaced when a
  # parent is supplied for a non-root catalog.
  set_parent <- !is_root && !is.null(parent_href)
  replaced <- c("self", "root", if (set_parent) "parent")
  catalog$links <- Filter(function(x) !x$rel %in% replaced, catalog$links)

  if (!is.null(self_href)) {
    catalog <- add_self_link(catalog, self_href)
  }
  catalog <- add_root_link(catalog, root_href, title = root_title)
  if (set_parent) {
    catalog <- add_link(
      catalog,
      rel = "parent",
      href = parent_href,
      type = "application/json",
      title = parent_title
    )
  }

  # Href of every link write_stac() is about to regenerate, used to report
  # leftover links that point at files it will not write
  rebuilt_hrefs <- character()
  attached_ids <- character()

  stored_children <- attr(catalog, "stac_children")
  if (!is.null(stored_children) && length(stored_children) > 0) {
    child_ids <- names(stored_children)
    owned_hrefs <- owned_child_item_hrefs(
      catalog,
      child_ids,
      "stac_child_hrefs",
      "stac_loaded_child_hrefs"
    )

    # Replace only the links this catalog owns. Links to resources that were
    # never attached (e.g. an already-published catalog) are left alone.
    catalog$links <- Filter(
      function(x) !(x$rel == "child" && x$href %in% owned_hrefs),
      catalog$links
    )

    for (child_id in child_ids) {
      child <- stored_children[[child_id]]
      child_file <- stac_catalog_filename(child)

      if (catalog_type == "absolute") {
        child_href <- paste0(strip_trailing_slashes(base_url), "/", child_id, "/", child_file)
      } else {
        child_href <- paste0("./", child_id, "/", child_file)
      }

      rebuilt_hrefs <- c(rebuilt_hrefs, child_href)
      catalog <- add_link(
        catalog,
        rel = "child",
        href = child_href,
        type = "application/json",
        title = child$title
      )
    }
    attached_ids <- c(attached_ids, child_ids)
  }

  stored_items <- attr(catalog, "stac_items")

  if (!is.null(stored_items) && length(stored_items) > 0) {
    item_ids <- vapply(
      stored_items,
      function(x) {
        x$id
      },
      character(1)
    )
    owned_hrefs <- owned_child_item_hrefs(
      catalog,
      item_ids,
      "stac_item_hrefs",
      "stac_loaded_item_hrefs"
    )

    catalog$links <- Filter(
      function(x) !(x$rel == "item" && x$href %in% owned_hrefs),
      catalog$links
    )

    for (item in stored_items) {
      item_file <- stac_item_filename(item$id)
      if (catalog_type == "absolute") {
        item_href <- paste0(strip_trailing_slashes(base_url), "/", item$id, "/", item_file)
      } else {
        item_href <- paste0("./", item$id, "/", item_file)
      }
      rebuilt_hrefs <- c(rebuilt_hrefs, item_href)
      catalog <- add_link(
        catalog,
        rel = "item",
        href = item_href,
        type = "application/geo+json",
        title = item$properties[["title"]]
      )
    }
    attached_ids <- c(attached_ids, item_ids)
  }

  # Ownership is recorded at add time, so a link that was hand-edited afterwards
  # is no longer recognized and survives the rebuild. Flag it rather than
  # silently emitting a link to a file that will never be written.
  orphans <- Filter(
    function(x) {
      x$rel %in% c("child", "item") &&
        !x$href %in% rebuilt_hrefs &&
        strsplit(sub("^[.]/", "", x$href), "/", fixed = TRUE)[[1]][[1]] %in%
          attached_ids
    },
    catalog$links
  )
  if (length(orphans) > 0) {
    cli::cli_warn(c(
      "{length(orphans)} {.val {orphans[[1]]$rel}} link{?s} point{?es} at",
      "{.val {orphans[[1]]$href}}, which is not the location",
      "write_stac() writes this {.val {orphans[[1]]$rel}} to.",
      i = "The link was left in place but the file is not written."
    ))
  }

  catalog
}


#' Href of the Child or Item Links a Catalog Owns
#'
#' @description
#' Internal function collecting the hrefs of the `child` or `item` links that
#' write_stac() should replace: the ones [add_child()] or [add_item()] created,
#' and the ones [read_stac()] loaded from disk. Both are recorded exactly when
#' the link is made, keyed by child or item id.
#'
#' @param catalog A STAC Catalog or Collection object.
#' @param attached_ids (character, required) Ids of the stored children or items.
#' @param recorded_attr (character, required) Name of the attribute holding hrefs
#'   recorded at add time.
#' @param loaded_attr (character, required) Name of the attribute holding hrefs
#'   recorded at read time.
#'
#' @return A character vector of hrefs owned by the catalog.
#'
#' @noRd
owned_child_item_hrefs <- function(
  catalog,
  attached_ids,
  recorded_attr,
  loaded_attr
) {
  empty <- stats::setNames(character(), character())
  recorded <- attr(catalog, recorded_attr) %||% empty
  loaded <- attr(catalog, loaded_attr) %||% empty

  unique(c(
    unname(recorded[intersect(attached_ids, names(recorded))]),
    unname(loaded[intersect(attached_ids, names(loaded))])
  ))
}


#' Update Item Links
#'
#' @description
#' Internal function to update links in an item.
#'
#' @noRd
update_item_links <- function(
  item,
  self_href,
  parent_href,
  root_href,
  parent_is_collection = FALSE,
  parent_title = NULL,
  root_title = NULL
) {
  # Replace the structural links. `self_href` is NULL for self-contained and
  # relative catalogs, where items carry no self link because it would have to
  # be absolute. Parent, collection and root links are only replaced when the
  # corresponding href is supplied.
  replaced <- c(
    "self",
    if (!is.null(parent_href)) c("parent", "collection"),
    if (!is.null(root_href)) "root"
  )
  item$links <- Filter(function(x) !x$rel %in% replaced, item$links)

  if (!is.null(self_href)) {
    item <- add_link(
      item,
      rel = "self",
      href = self_href,
      type = "application/geo+json"
    )
  }
  if (!is.null(parent_href)) {
    item <- add_link(
      item,
      rel = "parent",
      href = parent_href,
      type = "application/json",
      title = parent_title
    )
    # Only add collection link when parent is actually a collection
    if (parent_is_collection) {
      item <- add_link(
        item,
        rel = "collection",
        href = parent_href,
        type = "application/json",
        title = parent_title
      )
    }
  }
  if (!is.null(root_href)) {
    item <- add_link(
      item,
      rel = "root",
      href = root_href,
      type = "application/json",
      title = root_title
    )
  }

  item
}


# Reconcile an Item's `collection` field with its `collection` link.
#
# The Item schema ties the two together: a link with rel = "collection"
# requires the `collection` field, and with no such link the field is not
# allowed at all. add_item() keeps the pair in step when the parent is a
# Collection, but an item built by hand, or one carrying a `collection` id
# that was added to a plain Catalog, can reach the writer with only one half
# present. Both halves are checked here because every item is written through
# write_item(), whether on its own or as part of a tree.
#
# @keywords internal
reconcile_item_collection <- function(item) {
  has_link <- any(vapply(
    item$links,
    function(link) {
      identical(link$rel, "collection")
    },
    logical(1)
  ))
  has_field <- !is.null(item$collection)

  if (has_field && !has_link) {
    cli::cli_warn(c(
      paste(
        "Item {.val {item$id}} sets {.field collection}",
        "to {.val {item$collection}} but has no {.val collection} link."
      ),
      i = paste(
        "The Item schema does not allow the field without the link,",
        "so it has been dropped from the output."
      ),
      `>` = paste(
        "Keep the reference by adding the link:",
        "{.code add_link(item, \"collection\", href)}."
      )
    ))
    item$collection <- NULL
  } else if (has_link && !has_field) {
    cli::cli_warn(c(
      paste(
        "Item {.val {item$id}} has a {.val collection} link",
        "but no {.field collection} field."
      ),
      i = paste(
        "The Item schema requires the field whenever the link is present,",
        "so the written item will not validate."
      ),
      `>` = paste(
        "Set it with",
        "{.code stac_item(..., collection = <id>)}."
      )
    ))
  }

  item
}


#' Compute a relative path from a directory to a target file
#'
#' @param target Absolute path to the target file: POSIX `/...`, Windows
#'   drive-letter `C:/...` or `C:\...`, or UNC `\\server\share\...`.
#' @param from_dir Absolute path to the directory to compute relative to.
#' @return A relative path string with `/` separators, or `target` unchanged if
#'   it is a URL or already relative. A target on a different root than
#'   `from_dir` (e.g. another Windows drive or UNC server) cannot be expressed
#'   as a relative path, so it is returned as an absolute path with `/`
#'   separators.
#'
#' @noRd
make_relative_href <- function(target, from_dir) {
  if (
    is.null(target) ||
      grepl("://", target, fixed = TRUE) ||
      !is_absolute_local_path(target)
  ) {
    target
  } else {
    # normalizePath() returns backslashes on Windows; use forward slashes
    # throughout so the segment split below works on every platform
    target <- gsub("\\\\", "/", normalizePath(target, mustWork = FALSE))
    from_dir <- gsub("\\\\", "/", normalizePath(from_dir, mustWork = FALSE))

    # A relative path cannot cross roots (POSIX "/", a Windows drive letter,
    # or a UNC server), so a target on a different root stays absolute
    if (!identical(path_root(target), path_root(from_dir))) {
      target
    } else {
      target_parts <- Filter(nchar, strsplit(target, "/")[[1]])
      from_parts <- Filter(nchar, strsplit(from_dir, "/")[[1]])

      n <- min(length(target_parts), length(from_parts))
      common_len <- 0L
      for (i in seq_len(n)) {
        if (target_parts[i] == from_parts[i]) common_len <- i else break
      }

      up <- rep("..", length(from_parts) - common_len)
      down <- tail(target_parts, length(target_parts) - common_len)
      parts <- c(up, down)
      if (length(parts) == 0) "." else paste(parts, collapse = "/")
    }
  }
}


# TRUE for absolute local paths on any platform: POSIX "/...", Windows
# drive-letter paths "C:/..." or "C:\...", and UNC paths "\\server\share\...".
#
# @keywords internal
is_absolute_local_path <- function(x) {
  startsWith(x, "/") ||
    startsWith(x, "\\\\") ||
    grepl("^[A-Za-z]:[/\\\\]", x)
}


# The root a normalized (forward-slash) absolute path hangs from: "c:" for a
# Windows drive, the server name for a UNC path "//server/share/...", or "/"
# for POSIX. Two paths with different roots cannot be relativized against each
# other (a relative path cannot cross drives or servers).
#
# @keywords internal
path_root <- function(path) {
  if (grepl("^[A-Za-z]:/", path)) {
    tolower(substr(path, 1L, 2L))
  } else if (startsWith(path, "//")) {
    tolower(strsplit(path, "/", fixed = TRUE)[[1]][[3L]])
  } else {
    "/"
  }
}


#' Join a relative path onto a base URL
#'
#' Appends `rel` to `base`, collapsing any `.` and `..` segments so the result
#' is a clean absolute URL.
#'
#' @param base Absolute base URL, for example `"https://example.com/stac/item"`.
#' @param rel Relative path, for example `"../data/dem.tif"`.
#' @return An absolute URL string.
#'
#' @noRd
url_join <- function(base, rel) {
  matched <- regmatches(
    base,
    regexec("^([a-zA-Z][a-zA-Z0-9+.-]*://[^/]*)(/.*)?$", base)
  )[[1]]

  if (length(matched) == 3) {
    prefix <- matched[2]
    path <- matched[3]
  } else {
    prefix <- ""
    path <- base
  }

  segments <- Filter(
    nzchar,
    strsplit(paste0(path, "/", rel), "/", fixed = TRUE)[[1]]
  )

  resolved <- character(0)
  for (segment in segments) {
    if (segment == ".") {
      next
    } else if (segment == "..") {
      if (length(resolved) > 0) resolved <- resolved[-length(resolved)]
    } else {
      resolved <- c(resolved, segment)
    }
  }

  paste0(prefix, "/", paste(resolved, collapse = "/"))
}


#' Absolutize relative asset hrefs against an item's base URL
#'
#' Absolute published catalogs require absolute asset hrefs. Hrefs that are
#' already URLs are left alone; relative hrefs are resolved against
#' `item_base_url`; absolute local filesystem paths cannot be mapped to a URL
#' and are left unchanged with a warning.
#'
#' @noRd
absolutize_asset_hrefs <- function(item, item_base_url) {
  if (is.null(item$assets) || length(item$assets) == 0) {
    item
  } else {
    unresolved <- character(0)

    item$assets <- lapply(item$assets, function(a) {
      if (is.null(a$href)) {
        a
      } else if (grepl("://", a$href, fixed = TRUE)) {
        a
      } else if (is_absolute_local_path(a$href)) {
        unresolved <<- c(unresolved, a$href)
        a
      } else {
        a$href <- url_join(item_base_url, a$href)
        a
      }
    })

    if (length(unresolved) > 0) {
      cli::cli_warn(c(
        paste(
          "Item {.val {item$id}} has local asset paths",
          "that cannot be made absolute."
        ),
        i = paste(
          "An absolute catalog requires absolute asset hrefs,",
          "but a local filesystem path has no URL equivalent."
        ),
        x = "Left unchanged: {.file {unresolved}}",
        `>` = paste(
          "Give these assets URL hrefs, or paths relative",
          "to the item directory, before writing an absolute catalog."
        )
      ))
    }

    item
  }
}


#' Relativize absolute local asset hrefs against an item directory
#'
#' @noRd
relativize_asset_hrefs <- function(item, item_dir) {
  if (is.null(item$assets) || length(item$assets) == 0) {
    item
  } else {
    item$assets <- lapply(item$assets, function(a) {
      if (!is.null(a$href)) {
        a$href <- make_relative_href(a$href, item_dir)
      }
      a
    })
    item
  }
}


#' Internal function to remove stored child/item objects before writing to JSON.
#' This ensures only the standard STAC fields are written to the file.
#'
#' @noRd
strip_stored_objects <- function(stac_obj) {
  # Remove stac_children and stac_items attributes
  attr(stac_obj, "stac_children") <- NULL
  attr(stac_obj, "stac_items") <- NULL
  stac_obj
}


#' Read a STAC Catalog from Disk
#'
#' @description
#' Reads a STAC Catalog, Collection, or Item from a JSON file and returns the
#' corresponding S3 object (`stac_catalog`, `stac_collection`, or `stac_item`).
#' By default, follows local `child` and `item` links recursively and retains
#' the linked objects in memory. Set `recursive = FALSE` to read one file only.
#'
#' @details
#' Extension sub-objects such as bands and table columns are read as plain
#' lists, without invoking their constructors. JSON arrays may be represented
#' as R lists or vectors, so their R representation need not match the one used
#' to create the file. Core objects, links, assets, and extents are
#' reconstructed using package constructors and must satisfy their input checks.
#' Unrecognized top-level fields are retained in the object's `extra_fields`.
#'
#' Relative links are resolved against the directory of the file containing
#' them. Only `child` and `item` links are followed; links such as `root`,
#' `parent`, and `self` are retained but not followed. Recursive reading fails
#' for missing files, remote URLs, cycles, duplicate IDs under a parent, or
#' links to an unexpected object type. Use `recursive = FALSE` to inspect a
#' file without resolving its links. Loading a large tree can take substantial
#' time and memory. Hrefs are treated as filesystem paths, not decoded URI
#' references; percent-encoded paths and `file://` URLs are not supported.
#'
#' Writers serialize objects in the package's JSON format, not necessarily the
#' original formatting or field order. Some optional empty fields are omitted,
#' foreign members inside geometries and Collection extents are not retained,
#' and [write_item()] reconciles an Item's collection field and link. Therefore
#' reading and writing a file does not guarantee an identical file.
#'
#' @param file (character, required) Path to the STAC JSON file.
#' @param recursive (logical) Follow local child and Item links recursively.
#'   Default `TRUE`; use `FALSE` to read only `file`.
#'
#' @return An S3 object of class `stac_catalog`, `stac_collection`, or
#'   `stac_item`, depending on the `type` field in the JSON.
#'
#' @examples
#' \dontrun{
#' catalog <- read_stac("path/to/catalog.json")
#' item <- read_stac("path/to/item.json")
#' }
#'
#' @export
read_stac <- function(file, recursive = TRUE) {
  rlang::check_string(file, allow_empty = FALSE)
  rlang::check_bool(recursive)
  read_stac_node(file, recursive, character())
}

read_stac_node <- function(file, recursive, ancestors) {
  if (grepl("^[A-Za-z][A-Za-z0-9+.-]*://", file)) {
    cli::cli_abort(c(
      "Cannot read STAC URL {.val {file}}.",
      "i" = "Reading currently supports local filesystem paths only."
    ))
  }
  if (!file.exists(file)) {
    cli::cli_abort("File not found: {file}")
  }
  canonical <- normalizePath(file, winslash = "/", mustWork = TRUE)
  if (canonical %in% ancestors) {
    cli::cli_abort("Cycle detected while following STAC link: {.file {file}}.")
  }

  parsed <- jsonlite::fromJSON(file, simplifyVector = FALSE)

  if (is.null(parsed$type)) {
    cli::cli_abort("Invalid STAC file: missing 'type' field")
  }

  object <- switch(
    parsed$type,
    "Feature" = parse_stac_item(parsed),
    "Catalog" = parse_stac_catalog(parsed),
    "Collection" = parse_stac_collection(parsed),
    {
      cli::cli_warn("Unknown STAC type: {parsed$type}")
      parsed
    }
  )
  if (!recursive || !inherits(object, "stac_catalog")) {
    object
  } else {
    ancestors <- c(ancestors, canonical)
    base_path <- dirname(file)
    for (rel in c("child", "item")) {
      links <- Filter(function(link) identical(link$rel, rel), object$links)
      if (length(links) == 0L) {
        next
      }

      loaded <- lapply(links, function(link) {
        href <- link$href
        path <- if (
          is_absolute_local_path(href) ||
            grepl("^[A-Za-z][A-Za-z0-9+.-]*://", href)
        ) {
          href
        } else {
          file.path(base_path, href)
        }
        result <- read_stac_node(path, TRUE, ancestors)
        expected <- if (rel == "child") "stac_catalog" else "stac_item"
        if (!inherits(result, expected)) {
          cli::cli_abort(
            paste(
              "STAC {.val {rel}} link {.val {href}}",
              "does not point to a {expected}."
            )
          )
        }
        result
      })
      ids <- vapply(loaded, function(x) x$id, character(1))
      if (anyDuplicated(ids)) {
        cli::cli_abort(
          paste(
            "Duplicate {rel} IDs under STAC catalog",
            "{.val {object$id}}:",
            "{.val {unique(ids[duplicated(ids)])}}."
          )
        )
      }
      hrefs <- stats::setNames(
        vapply(links, function(x) x$href, character(1)),
        ids
      )
      if (rel == "child") {
        attr(object, "stac_children") <- stats::setNames(loaded, ids)
        attr(object, "stac_loaded_child_hrefs") <- hrefs
      } else {
        attr(object, "stac_items") <- loaded
        attr(object, "stac_loaded_item_hrefs") <- hrefs
      }
    }
    object
  }
}


#' Reconstruct a stac_item S3 object from a Parsed JSON List
#'
#' @noRd
parse_stac_item <- function(parsed) {
  # A JSON array of scalars parses as a list of length-1 values while the
  # writers hold such fields as vectors, so flatten them back: the read model
  # then matches the built model, and re-writing the item reproduces the file.
  props <- flatten_json_scalars(parsed$properties) %||% list()

  # Do not pass the range as constructor arguments when datetime is present:
  # stac_item() otherwise replaces the instant with NULL.
  dt <- props$datetime
  start_dt <- props$start_datetime
  end_dt <- props$end_datetime

  item <- stac_item(
    id = parsed$id,
    # Coordinates parse as nested lists; flatten scalar arrays back to
    # vectors so the geometry serialises exactly as it was written
    geometry = flatten_json_scalars(parsed$geometry),
    bbox = if (!is.null(parsed$bbox)) unlist(parsed$bbox) else NULL,
    datetime = dt,
    start_datetime = if (is.null(dt)) start_dt else NULL,
    end_datetime = if (is.null(dt)) end_dt else NULL,
    properties = props,
    assets = parsed$assets %||% list(),
    links = parsed$links %||% list(),
    stac_version = parsed$stac_version %||% "1.1.0",
    stac_extensions = if (!is.null(parsed$stac_extensions)) {
      unlist(parsed$stac_extensions)
    } else {
      NULL
    },
    collection = parsed$collection
  )

  # Preserve original property values, including datetime spelling and nulls.
  item$properties <- props
  known <- c(
    "type",
    "stac_version",
    "id",
    "geometry",
    "bbox",
    "properties",
    "links",
    "assets",
    "stac_extensions",
    "collection"
  )
  item$extra_fields <- parsed[setdiff(names(parsed), known)]
  item
}


#' Reconstruct a stac_catalog S3 object from a Parsed JSON List
#'
#' @noRd
parse_stac_catalog <- function(parsed) {
  known <- c(
    "type",
    "stac_version",
    "id",
    "description",
    "title",
    "stac_extensions",
    "conformsTo",
    "links"
  )
  extra <- parsed[setdiff(names(parsed), known)]

  catalog <- do.call(
    stac_catalog,
    c(
      list(
        id = parsed$id,
        description = parsed$description,
        title = parsed$title,
        stac_version = parsed$stac_version %||% "1.1.0",
        stac_extensions = if (!is.null(parsed$stac_extensions)) {
          unlist(parsed$stac_extensions)
        } else {
          NULL
        },
        conformsTo = if (!is.null(parsed$conformsTo)) {
          unlist(parsed$conformsTo)
        } else {
          NULL
        },
        links = parsed$links %||% list()
      ),
      extra
    )
  )

  catalog
}


#' Reconstruct a stac_collection S3 object from a Parsed JSON List
#'
#' @noRd
parse_stac_collection <- function(parsed) {
  known <- c(
    "type",
    "stac_version",
    "id",
    "description",
    "title",
    "stac_extensions",
    "conformsTo",
    "links",
    "license",
    "extent",
    "keywords",
    "providers",
    "summaries",
    "assets"
  )
  extra <- parsed[setdiff(names(parsed), known)]

  # Reconstruct extent: bbox arrays come back as lists and need unlist()
  extent_list <- list(
    spatial = list(
      bbox = lapply(parsed$extent$spatial$bbox, unlist)
    ),
    temporal = list(
      interval = parsed$extent$temporal$interval
    )
  )

  collection <- do.call(
    stac_collection,
    c(
      list(
        id = parsed$id,
        description = parsed$description,
        license = parsed$license,
        extent = extent_list,
        title = parsed$title,
        stac_version = parsed$stac_version %||% "1.1.0",
        stac_extensions = if (!is.null(parsed$stac_extensions)) {
          unlist(parsed$stac_extensions)
        } else {
          NULL
        },
        keywords = if (!is.null(parsed$keywords)) {
          unlist(parsed$keywords)
        } else {
          NULL
        },
        providers = parsed$providers,
        summaries = parsed$summaries,
        assets = parsed$assets,
        conformsTo = if (!is.null(parsed$conformsTo)) {
          unlist(parsed$conformsTo)
        } else {
          NULL
        },
        links = parsed$links %||% list()
      ),
      extra
    )
  )

  collection
}


#' Get Stored Children from Catalog
#'
#' @description
#' Retrieves the stored child catalogs/collections from a catalog object.
#' When children are not in memory (e.g. after
#' `read_stac(recursive = FALSE)`), set `resolve = TRUE` to follow the `child`
#' links and load them from disk.
#'
#' @param catalog A STAC Catalog or Collection object.
#' @param resolve (logical) If `TRUE` and no children are stored in memory,
#'   follow the `child` links and read each one from disk. Relative hrefs are
#'   resolved against `base_path`. Default is `FALSE`.
#' @param base_path (character) Directory used to resolve relative hrefs when
#'   `resolve = TRUE`. Defaults to the working directory.
#'
#' @return A named list of child catalogs/collections, or NULL if none exist.
#'
#' @examples
#' \dontrun{
#' # In-memory children
#' children <- get_children(catalog)
#'
#' # After read_stac(), follow links from disk
#' catalog <- read_stac("path/to/catalog.json", recursive = FALSE)
#' children <- get_children(catalog, resolve = TRUE, base_path = "path/to")
#' names(children)
#' }
#'
#' @export
get_children <- function(catalog, resolve = FALSE, base_path = ".") {
  if (!inherits(catalog, "stac_catalog")) {
    cli::cli_abort("'catalog' must be a stac_catalog or stac_collection object")
  }
  stored <- attr(catalog, "stac_children")
  if (!is.null(stored) || !resolve) {
    stored
  } else {
    child_links <- Filter(
      function(link) link$rel == "child",
      catalog$links
    )
    if (length(child_links) == 0) {
      NULL
    } else {
      children <- lapply(child_links, function(link) {
        href <- link$href
        if (!grepl("^https?://", href) && !startsWith(href, "/")) {
          href <- file.path(base_path, href)
        }
        read_stac(href, recursive = FALSE)
      })
      ids <- vapply(children, function(x) x$id, character(1))
      stats::setNames(children, ids)
    }
  }
}


#' Get Stored Items from Catalog or Collection
#'
#' @description
#' Retrieves complete Item objects retained in the internal `"stac_items"`
#' attribute of a catalog or collection. The catalog's `links` property contains
#' only links to those Items, not the Items themselves.
#' When items are not in memory (e.g. after `read_stac(recursive = FALSE)`), set
#' `resolve = TRUE` to follow the `item` links and load them from disk.
#'
#' @param catalog A STAC Catalog or Collection object.
#' @param resolve (logical) If `TRUE` and no items are stored in memory,
#'   follow the `item` links and read each one from disk. Relative hrefs are
#'   resolved against `base_path`. Default is `FALSE`.
#' @param base_path (character) Directory used to resolve relative hrefs when
#'   `resolve = TRUE`. Defaults to the working directory.
#'
#' @return A list of items, or NULL if none exist.
#'
#' @examples
#' \dontrun{
#' # In-memory items
#' items <- get_items(collection)
#'
#' # After read_stac(), follow links from disk
#' collection <- read_stac("path/to/collection.json", recursive = FALSE)
#' items <- get_items(collection, resolve = TRUE, base_path = "path/to")
#' length(items)
#' }
#'
#' @export
get_items <- function(catalog, resolve = FALSE, base_path = ".") {
  if (!inherits(catalog, "stac_catalog")) {
    cli::cli_abort("'catalog' must be a stac_catalog or stac_collection object")
  }
  stored <- attr(catalog, "stac_items")
  if (!is.null(stored) || !resolve) {
    stored
  } else {
    item_links <- Filter(
      function(link) link$rel == "item",
      catalog$links
    )
    if (length(item_links) == 0) {
      NULL
    } else {
      lapply(item_links, function(link) {
        href <- link$href
        if (!grepl("^https?://", href) && !startsWith(href, "/")) {
          href <- file.path(base_path, href)
        }
        read_stac(href)
      })
    }
  }
}
