# Registry of the STAC extensions bundled with stacbuildr: each extension's
# short name (the path segment in its stac-extensions.github.io schema URI)
# mapped to the schema version this package targets. The add_*_extension()
# functions declare their schema via add_stac_extension(), which reads this
# table, so a version bump is a one-line change here.
stac_extension_registry <- c(
  classification = "v2.0.0",
  datacube = "v2.3.0",
  eo = "v1.1.0",
  projection = "v2.1.0",
  raster = "v1.1.0",
  scientific = "v1.0.0",
  table = "v1.3.0"
)


# Schema URI for a bundled extension; `version` overrides the registry
# default. An unknown name aborts so a typo fails loudly instead of writing
# a wrong URI.
extension_schema_uri <- function(name, version = NULL) {
  if (!name %in% names(stac_extension_registry)) {
    cli::cli_abort(c(
      "Unknown stacbuildr extension: {.val {name}}.",
      i = "Known extensions: {.val {names(stac_extension_registry)}}."
    ))
  }
  version <- version %||% stac_extension_registry[[name]]
  return(paste0(
    "https://stac-extensions.github.io/",
    name,
    "/",
    version,
    "/schema.json"
  ))
}


# Declare a bundled extension on a STAC object: appends its schema URI to
# `stac_extensions` (at most once). Works on items and collections alike,
# since both carry the field.
add_stac_extension <- function(x, name, version = NULL) {
  return(declare_stac_extension_uri(
    x,
    name,
    extension_schema_uri(name, version)
  ))
}


# An empty fragment points to the same document, but the schemas require
# the canonical declaration without it.
canonical_extension_uri <- function(uri) {
  return(sub("^([^#]*schema\\.json)#$", "\\1", uri))
}


stac_extension_uris <- function(extensions, name) {
  return(grep(
    paste0(
      "^https?://stac-extensions\\.github\\.io/",
      name,
      "/[^/?#]+/schema\\.json([?#].*)?$"
    ),
    canonical_extension_uri(extensions),
    value = TRUE
  ))
}


# Use a known URI when copying fields rather than writing new ones.
declare_stac_extension_uri <- function(x, name, uri) {
  if (name %in% c("eo", "raster")) {
    conflicts <- setdiff(stac_extension_uris(x$stac_extensions, name), uri)
    if (length(conflicts) > 0L) {
      cli::cli_abort(c(
        "Cannot declare {.val {uri}} alongside conflicting {name} declarations: {.val {conflicts}}.",
        i = "Migrate the {name} fields and their schema declaration together before retrying."
      ))
    }
    extensions <- x$stac_extensions
    existing <- canonical_extension_uri(extensions) %in% uri
    if (any(existing)) {
      extensions[existing] <- uri
      x$stac_extensions <- extensions[!existing | !duplicated(extensions)]
      return(x)
    }
  }

  if (is.null(x$stac_extensions)) {
    x$stac_extensions <- character(0)
  }
  if (!uri %in% x$stac_extensions) {
    x$stac_extensions <- c(x$stac_extensions, uri)
  }
  return(x)
}
