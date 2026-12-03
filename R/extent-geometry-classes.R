# Extent class combining spatial and temporal. Built only through stac_extent(),
# which validates both halves, so the constructor only guards against misuse.
Extent <- function(spatial = NULL, temporal = NULL) {
  object <- list(spatial = spatial, temporal = temporal)
  if (!is.list(object[["spatial"]]) || is.null(object[["spatial"]][["bbox"]])) {
    cli::cli_abort("spatial must be a list with a 'bbox' element.")
  }
  if (!is.list(object[["temporal"]]) ||
      is.null(object[["temporal"]][["interval"]])) {
    cli::cli_abort("temporal must be a list with an 'interval' element.")
  }
  class(object) <- c("Extent", "stac_object")
  return(object)
}

#' Create a GeoJSON Geometry
#'
#' @description
#' Creates an S3 representation of a GeoJSON geometry. Plain GeoJSON lists are
#' accepted by [stac_item()] and converted automatically, so this constructor is
#' mainly useful when building or inspecting geometries directly.
#'
#' @param type A GeoJSON geometry type.
#' @param coordinates Coordinates for every geometry type except
#'   `"GeometryCollection"`.
#' @param geometries A list of geometries for `"GeometryCollection"`. Plain
#'   GeoJSON geometry lists are converted recursively.
#'
#' @return A `stac_geometry` S3 object. Access its fields with `$`, for example
#'   `geometry$type` and `geometry$coordinates`.
#'
#' @examples
#' geometry <- stac_geometry("Point", coordinates = c(-105, 40))
#' geometry$type
#' geometry$coordinates
#'
#' @export
stac_geometry <- function(type,
                          coordinates = NULL,
                          geometries = list()) {
  if (identical(type, "GeometryCollection")) {
    geometries <- lapply(geometries, as_stac_geometry)
  }
  object <- list(type = type,
                 coordinates = coordinates,
                 geometries = geometries)
  if (!is.character(object[["type"]])) {
    cli::cli_abort("type must be character.")
  }
  if (!is.list(object[["geometries"]])) {
    cli::cli_abort("geometries must be list.")
  }
  valid_types <- c(
    "Point",
    "LineString",
    "Polygon",
    "MultiPoint",
    "MultiLineString",
    "MultiPolygon",
    "GeometryCollection"
  )
  if (length(object$type) != 1L ||
      !(object$type %in% valid_types)) {
    cli::cli_abort(glue::glue(
      "Geometry type '{paste(object$type, collapse = ', ')}' is not valid. ",
      "Must be one of: {paste(valid_types, collapse = ', ')}"
    ))
  }
  if (object$type == "GeometryCollection") {
    if (!is.null(object$coordinates)) {
      cli::cli_abort("GeometryCollection must not have coordinates")
    }
    if (!all(vapply(object$geometries, inherits, logical(1), what = "stac_geometry"))) {
      cli::cli_abort("GeometryCollection must contain only stac_geometry objects")
    }
  } else if (is.null(object$coordinates)) {
    cli::cli_abort("Geometry must have coordinates unless type is GeometryCollection")
  }
  class(object) <- c("stac_geometry", "stac_object")
  return(object)
}

# Normalize plain GeoJSON lists at public object boundaries.
as_stac_geometry <- function(x) {
  if (is.null(x) || inherits(x, "stac_geometry")) {
    return(x)
  }
  if (!is.list(x)) {
    cli::cli_abort(
      c(
        "'geometry' must be a stac_geometry or a GeoJSON geometry list.",
        i = "Use stac_geometry() to build one."
      )
    )
  }
  if (is.null(x[["type"]])) {
    cli::cli_abort("'geometry' must have a 'type' field.")
  }
  return(stac_geometry(
    type = x[["type"]],
    coordinates = x[["coordinates"]],
    geometries = x[["geometries"]] %||%
      list()
  ))
}

# Print methods -----------------------------------------------------------

# Format one bbox as "[w, s, e, n]", or with the elevation pair for a 3D bbox.
stac_format_bbox <- function(bbox) {
  if (length(bbox) == 6L) {
    return(as.character(glue::glue(
      "[{stac_fmt_numbers(bbox[c(1, 2, 4, 5)])}] elev ",
      "[{stac_fmt_numbers(bbox[c(3, 6)])}]"
    )))
  }
  return(as.character(glue::glue("[{stac_fmt_numbers(bbox)}]")))
}

# Format one interval as "start / end", with ".." for an open end.
stac_format_interval <- function(interval) {
  ends <- vapply(interval, function(v) {
    return(if (is.null(v) ||
               length(v) == 0L || is.na(v))
      ".."
      else
        as.character(v))
  }, character(1))
  return(paste(ends, collapse = " / "))
}

#'
#' @exportS3Method
print.Extent <- function(x, ...) {
  stac_print_header("STAC Extent")

  bboxes <- x$spatial$bbox
  intervals <- x$temporal$interval

  # The first bbox and interval are the overall extent; any others are the
  # more precise sub-regions and sub-periods the spec allows.
  stac_print_list_fields(list(
    bbox = if (length(bboxes) > 0)
      stac_format_bbox(bboxes[[1]]),
    datetime = if (length(intervals) > 0)
      stac_format_interval(intervals[[1]])
  ))

  if (length(bboxes) > 1L) {
    stac_print_field("sub-regions",
                     stac_fmt_value(length(bboxes) - 1L),
                     stac_style_count)
  }
  if (length(intervals) > 1L) {
    stac_print_field("sub-periods",
                     stac_fmt_value(length(intervals) - 1L),
                     stac_style_count)
  }

  return(invisible(x))
}

#'
#' @exportS3Method
print.stac_geometry <- function(x, ...) {
  stac_print_header("Geometry")
  value <- if (x$type == "GeometryCollection") {
    glue::glue("{length(x$geometries)} geometries")
  } else {
    stac_geometry_summary(x$coordinates)
  }
  stac_print_list_fields(list(type = x$type, coordinates = value),
                         styles = list(type = stac_style_key))
  return(invisible(x))
}

# GeoJSON coordinates nest differently per geometry type, so report the
# position count rather than trying to render them.
stac_geometry_summary <- function(coords) {
  if (is.null(coords)) {
    return(NULL)
  }
  if (is.numeric(coords) && !is.list(coords)) {
    return(as.character(glue::glue("[{stac_fmt_numbers(coords)}]")))
  }
  n <- length(unlist(coords)) %/% 2L
  return(as.character(glue::glue("{n} position{if (n == 1L) '' else 's'}")))
}


# Methods to support serialization to JSON
#'
#' @exportS3Method
as.list.Extent <- function(x, ...) {
  # Strip names so each interval serialises as a JSON array, not an object.
  # list(start = "...", end = "...") would otherwise become {"start":...}.
  return(list(
    spatial = list(bbox = x$spatial$bbox),
    temporal = list(interval = lapply(x$temporal$interval, unname))
  ))
}

#'
#' @exportS3Method
as.list.stac_geometry <- function(x, ...) {
  # Guard the comparison: a mutated multi-value or non-character type must
  # not crash the conversion (validate_geometry() reports it as an error)
  if (is.character(x$type) &&
      length(x$type) == 1L && !is.na(x$type) &&
      x$type == "GeometryCollection") {
    return(list(
      type = x$type,
      geometries = lapply(x$geometries, as.list)
    ))
  }
  return(list(type = x$type, coordinates = x$coordinates))
}
