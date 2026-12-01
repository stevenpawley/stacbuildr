# Extension sub-objects are stored as plain lists ---------------------------
#
# STAC JSON carries values, not R classes: an `as.list.<class>()` method turns
# an extension object into its JSON form, and nothing in the file records which
# class produced it. So stacbuildr stores the objects that live *inside* an
# extension field -- bands, table:columns, classification:classes, pc:schemas,
# cube:dimensions, renders, sci:publications -- in that same plain-list form,
# the way pystac keeps them as dicts. A write/read round-trip is then lossless
# by construction: reading does no class inference, so there is nothing to get
# wrong, nothing to silently degrade, and custom properties survive untouched.
#
# The typed layer stays where it earns its keep. The constructors validate, and
# their print() methods render an object readably, so the writers run incoming
# values through the matching `as_*()` helper below before storing them. What is
# stored is always the plain form -- never the classed rebuild -- so a
# constructor default such as `raster_band(scale = 1, offset = 0)` cannot leak
# into the JSON of a band that never carried those fields.

# JSON field name -> constructor argument, for the fields a serialiser writes
# with an extension prefix. Only the EO and Raster extensions rename anything;
# every other extension object uses the constructor's own argument names.
#
# @keywords internal
stac_object_field_aliases <- list(
  eo_band = c(
    "eo:common_name" = "common_name",
    "eo:center_wavelength" = "center_wavelength",
    "eo:full_width_half_max" = "full_width_half_max",
    "eo:solar_illumination" = "solar_illumination"
  ),
  raster_band = c(
    "raster:sampling" = "sampling",
    "raster:bits_per_sample" = "bits_per_sample",
    "raster:spatial_resolution" = "spatial_resolution",
    "raster:scale" = "scale",
    "raster:offset" = "offset",
    "raster:histogram" = "histogram"
  )
)

# JSON arrays of scalars parse with simplifyVector = FALSE as unnamed lists of
# length-1 atomics, while connectors and constructors expect plain vectors
# (buckets, coordinates, ...). A single-element array is left as a list: that is
# how the writers mark a value that must not be unboxed (see as_json_array()),
# so keeping it makes the read form match the form a writer stores.
#
# @keywords internal
flatten_json_scalars <- function(x) {
  if (is.null(x) || !is.list(x)) {
    return(x)
  }
  if (!is.null(names(x))) {
    return(lapply(x, flatten_json_scalars))
  }
  if (length(x) > 1L && stac_homogeneous_scalars(x)) {
    return(unlist(x, use.names = FALSE))
  }
  return(lapply(x, flatten_json_scalars))
}

# TRUE when every element is a single atomic value and all of them are the same
# kind of value, so that unlisting cannot coerce anything. Integers and doubles
# count as one kind: a JSON number does not distinguish them.
#
# @keywords internal
stac_homogeneous_scalars <- function(x) {
  kinds <- vapply(
    x,
    function(e) {
      if (!is.atomic(e) || length(e) != 1L) {
        return(NA_character_)
      }
      kind <- class(e)[1]
      return(if (kind %in% c("integer", "numeric")) "number" else kind)
    },
    character(1)
  )
  return(!anyNA(kinds) && length(unique(kinds)) == 1L)
}

# Map prefixed JSON names back to the bare argument names the constructors
# take. A bare name already present wins, so an object carrying both spellings
# keeps the value it was given under the unprefixed name.
#
# @keywords internal
stac_unprefix_fields <- function(x, aliases) {
  for (prefixed in names(aliases)) {
    bare <- unname(aliases[[prefixed]])
    if (!is.null(x[[prefixed]]) && is.null(x[[bare]])) {
      x[[bare]] <- x[[prefixed]]
      x[[prefixed]] <- NULL
    }
  }
  return(x)
}

# Rebuild one extension sub-object from its stored plain list. Used to validate
# writer input and to produce a printable object on demand; `prep` fixes up
# nested objects whose own constructor wants them classed.
#
# @keywords internal
stac_as_object <- function(x, constructor, cls, prep = NULL) {
  if (inherits(x, cls)) {
    return(x)
  }
  if (!is.list(x)) {
    cli::cli_abort(c(
      "Expected a {.cls {cls}} object or a list, not {.cls {class(x)}}.",
      i = "Build one with {.fn {cls}}."
    ))
  }

  args <- stac_unprefix_fields(
    flatten_json_scalars(x),
    stac_object_field_aliases[[cls]] %||% character()
  )
  # The stored form of a one-element JSON array is an unnamed list of one
  # scalar (see as_json_array()), while the constructors type those fields as
  # vectors, so hand them back the vector they expect
  args <- lapply(args, stac_array_to_vector)
  if (!is.null(prep)) {
    args <- prep(args)
  }
  return(do.call(constructor, args))
}

# An unnamed list of scalars folds back to the vector a constructor takes.
# @keywords internal
stac_array_to_vector <- function(x) {
  if (
    is.list(x) &&
      is.null(names(x)) &&
      length(x) > 0 &&
      all(vapply(
        x,
        function(e) is.atomic(e) && length(e) == 1L,
        logical(1)
      ))
  ) {
    return(unlist(x, use.names = FALSE))
  }
  return(x)
}

# Rebuild a stored extension object as the class the matching constructor
# makes. The writers use these to validate the values they are given; the
# stored form is always the plain list, so read_stac() never needs them.
#
# @keywords internal
as_eo_band <- function(x) {
  return(stac_as_object(x, eo_band, "eo_band"))
}

#' @keywords internal
as_raster_band <- function(x) {
  return(stac_as_object(x, raster_band, "raster_band", prep = function(args) {
    if (!is.null(args$statistics)) {
      args$statistics <- as_raster_statistics(args$statistics)
    }
    if (!is.null(args$histogram)) {
      args$histogram <- as_raster_histogram(args$histogram)
    }
    return(args)
  }))
}

#' @keywords internal
as_table_column <- function(x) {
  return(stac_as_object(x, table_column, "table_column"))
}

#' @keywords internal
as_classification_class <- function(x) {
  return(stac_as_object(x, classification_class, "classification_class"))
}

#' @keywords internal
as_classification_bitfield <- function(x) {
  return(stac_as_object(
    x,
    classification_bitfield,
    "classification_bitfield",
    prep = function(args) {
      if (!is.null(args$classes)) {
        args$classes <- lapply(args$classes, as_classification_class)
      }
      return(args)
    }
  ))
}

#' @keywords internal
as_pc_schema <- function(x) {
  return(stac_as_object(x, pc_schema, "pc_schema"))
}

#' @keywords internal
as_pc_statistic <- function(x) {
  return(stac_as_object(x, pc_statistic, "pc_statistic"))
}

#' @keywords internal
as_cube_dimension <- function(x) {
  return(stac_as_object(x, cube_dimension, "cube_dimension"))
}

#' @keywords internal
as_cube_variable <- function(x) {
  return(stac_as_object(x, cube_variable, "cube_variable"))
}

#' @keywords internal
as_render_object <- function(x) {
  return(stac_as_object(x, render_object, "render_object"))
}

#' @keywords internal
as_scientific_publication <- function(x) {
  return(
    stac_as_object(x, scientific_publication, "scientific_publication")
  )
}

# Validate a list of extension sub-objects against the class that describes
# them, then return the entries as they will be stored and serialised. Input
# may mix classed objects and plain lists; each entry is validated, and the
# plain form of the whole list is what comes back.
#
# @keywords internal
stac_plain_objects <- function(x, as_object, arg, what) {
  if (is.null(x)) {
    return(NULL)
  }
  if (!is.list(x) || length(x) == 0) {
    cli::cli_abort(
      "'{arg}' must be a non-empty list of {what} objects or lists."
    )
  }

  for (i in seq_along(x)) {
    if (!is.list(x[[i]])) {
      cli::cli_abort("'{arg}[[{i}]]' is not a valid {what} object.")
    }
    tryCatch(
      as_object(x[[i]]),
      error = function(e) {
        cli::cli_abort(c(
          "'{arg}[[{i}]]' is not a valid {what} object.",
          x = conditionMessage(e)
        ))
      }
    )
  }

  return(stac_to_nested_list(x))
}

# The `bands` array is STAC Common Metadata: since 1.1 one band object carries
# the fields of every extension that describes it, so `eo:common_name` and
# `raster:scale` can sit on the same entry. An entry is therefore validated
# against each view that applies rather than one class being chosen for the
# whole array, which is what previously mis-classed EO bands on an item that
# also declared the Raster extension.
#
# @keywords internal
stac_band_views <- function(entry) {
  fields <- names(entry) %||% character(0)

  views <- character(0)
  if (
    any(startsWith(fields, "raster:")) ||
      any(fields %in% c("data_type", "nodata", "unit", "statistics"))
  ) {
    views <- c(views, "raster_band")
  }
  if (
    any(startsWith(fields, "eo:")) ||
      any(
        fields %in%
          c(
            "common_name",
            "center_wavelength",
            "full_width_half_max",
            "solar_illumination"
          )
      )
  ) {
    views <- c(views, "eo_band")
  }
  return(views)
}

# Validate a `bands` array and return its stored plain-list form.
#
# @keywords internal
stac_plain_bands <- function(bands, arg = "bands") {
  if (inherits(bands, "stac_object")) {
    cli::cli_abort(c(
      "'{arg}' must be a list of band objects.",
      i = "Pass bands = list(band_from_file(...)), not bands = band_from_file(...)."
    ))
  }
  if (!is.list(bands)) {
    cli::cli_abort("'{arg}' must be a list of band objects or lists.")
  }

  for (i in seq_along(bands)) {
    entry <- bands[[i]]
    if (!is.list(entry)) {
      cli::cli_abort("'{arg}[[{i}]]' is not a valid band object.")
    }
    if (inherits(entry, "stac_object")) {
      next
    }
    for (view in stac_band_views(entry)) {
      tryCatch(
        if (identical(view, "raster_band")) as_raster_band(entry) else {
          as_eo_band(entry)
        },
        error = function(e) {
          cli::cli_abort(c(
            "'{arg}[[{i}]]' is not a valid STAC band object.",
            x = conditionMessage(e)
          ))
        }
      )
    }
  }

  return(stac_to_nested_list(bands))
}
