# Common argument checks ---------------------------------------------------

# These helpers keep constructor validation consistent. They return their
# input invisibly so callers can use them either as statements or inline.
# Single-string checks are delegated to rlang::check_string(); note its
# allow_empty default is TRUE, so strict call sites pass allow_empty = FALSE.

# The package targets STAC 1.1.0. Other versions are accepted but warned
# about, since support for them is not maintained.
warn_unsupported_stac_version <- function(stac_version) {
  if (!identical(stac_version, "1.1.0")) {
    cli::cli_warn(c(
      "stac_version {.val {stac_version}} is not supported by this package.",
      i = "stacbuildr targets STAC {.val 1.1.0}; output for other versions may not validate."
    ))
  }
  invisible(stac_version)
}


# Rules shared by the constructors and the offline validator, so each rule
# is stated once.

stac_version_pattern <- "^[0-9]+\\.[0-9]+\\.[0-9]+(-[0-9A-Za-z.-]+)?$"

# GeoJSON geometry types (RFC 7946).
geojson_geometry_types <- c(
  "Point",
  "LineString",
  "Polygon",
  "MultiPoint",
  "MultiLineString",
  "MultiPolygon",
  "GeometryCollection"
)

# STAC data types (core bands.json).
stac_data_types <- c(
  "int8",
  "int16",
  "int32",
  "int64",
  "uint8",
  "uint16",
  "uint32",
  "uint64",
  "float16",
  "float32",
  "float64",
  "cint16",
  "cint32",
  "cfloat32",
  "cfloat64",
  "other"
)

# Raster v1.1 spellings for nonfinite nodata values.
stac_nodata_strings <- c("nan", "inf", "-inf")


check_character_vector <- function(
  x,
  arg,
  allow_null = FALSE,
  allow_na = FALSE,
  allow_empty = TRUE
) {
  if (is.null(x) && allow_null) {
    return(invisible(x))
  }

  if (!is.character(x)) {
    cli::cli_abort(
      "{.arg {arg}} must be {if (allow_null) 'NULL or ' else ''}a character vector."
    )
  }
  if (!allow_empty && length(x) == 0L) {
    cli::cli_abort("{.arg {arg}} must contain at least one value.")
  }
  if (!allow_na && anyNA(x)) {
    cli::cli_abort("{.arg {arg}} must not contain missing values.")
  }

  invisible(x)
}


# Core STAC bounding-box rules --------------------------------------------

# The bbox rules shared by every constructor and the offline validator. A STAC
# bbox is a numeric vector of 4 numbers (west, south, east, north) or 6
# (west, south, min elevation, east, north, max elevation) in WGS84 degrees:
# west/east in [-180, 180], south/north in [-90, 90], south <= north and, for
# 3D, min elevation <= max elevation. West may exceed east: RFC 7946 section
# 5.2 represents a bbox crossing the antimeridian that way. NA is never valid:
# JSON has no representation for it. Returns a character vector of messages
# (empty when valid) so the offline validator can collect errors instead of
# aborting. `wgs84 = FALSE` skips the degree ranges for bboxes in a native CRS
# (e.g. proj:bbox); ordering rules still apply.
bbox_errors <- function(bbox, prefix = "bbox", wgs84 = TRUE) {
  if (!is.numeric(bbox)) {
    return(paste0(prefix, " must be a numeric vector"))
  }
  if (anyNA(bbox)) {
    return(paste0(prefix, " must not contain missing values"))
  }
  if (!length(bbox) %in% c(4L, 6L)) {
    return(paste0(prefix, " must be a numeric vector of length 4 or 6"))
  }

  errors <- character()
  if (wgs84) {
    west <- bbox[1]
    east <- if (length(bbox) == 4L) bbox[3] else bbox[4]
    if (west < -180 || west > 180) {
      errors <- c(
        errors,
        glue::glue("{prefix}: west ({west}) must be in [-180, 180]")
      )
    }
    if (east < -180 || east > 180) {
      errors <- c(
        errors,
        glue::glue("{prefix}: east ({east}) must be in [-180, 180]")
      )
    }
    south <- bbox[2]
    north <- if (length(bbox) == 4L) bbox[4] else bbox[5]
    if (south < -90 || south > 90) {
      errors <- c(
        errors,
        glue::glue("{prefix}: south ({south}) must be in [-90, 90]")
      )
    }
    if (north < -90 || north > 90) {
      errors <- c(
        errors,
        glue::glue("{prefix}: north ({north}) must be in [-90, 90]")
      )
    }
  }

  south <- bbox[2]
  north <- if (length(bbox) == 4L) bbox[4] else bbox[5]
  if (south > north) {
    errors <- c(
      errors,
      glue::glue("{prefix}: south ({south}) must be <= north ({north})")
    )
  }
  if (length(bbox) == 6L && bbox[3] > bbox[6]) {
    errors <- c(
      errors,
      glue::glue(
        "{prefix}: min elevation ({bbox[3]}) must be <= ",
        "max elevation ({bbox[6]})"
      )
    )
  }

  return(errors)
}

# Constructor-facing version of bbox_errors(): aborts with cli on the first
# failing rule instead of returning messages.
bbox_check <- function(x, arg = "bbox", allow_null = FALSE, wgs84 = TRUE) {
  if (is.null(x) && allow_null) {
    return(invisible(x))
  }
  errors <- bbox_errors(x, prefix = arg, wgs84 = wgs84)
  if (length(errors) > 0) {
    cli::cli_abort(errors)
  }
  return(invisible(x))
}


# Core STAC datetime rules -------------------------------------------------

# STAC datetimes must be RFC 3339 date-times in UTC: the published schemas
# enforce "format": "date-time" plus the pattern "(\+00:00|Z)$", so only a
# "Z" or "+00:00" offset is acceptable.  Leap seconds (":60") are allowed by
# RFC 3339.

stac_datetime_pattern <- paste0(
  "^([0-9]{4})-([0-9]{2})-([0-9]{2})[Tt ]([0-9]{2}):([0-9]{2}):([0-9]{2})",
  "(\\.[0-9]+)?(Z|\\+00:00)$"
)

# TRUE when x is a single string holding a valid RFC 3339 UTC timestamp,
# including calendar validation (e.g. rejects 2023-02-30).
is_stac_datetime <- function(x) {
  if (!is.character(x) || length(x) != 1L || is.na(x)) {
    return(FALSE)
  }
  m <- regmatches(x, regexec(stac_datetime_pattern, x))[[1]]
  if (length(m) == 0L) {
    return(FALSE)
  }
  year <- as.integer(m[2])
  month <- as.integer(m[3])
  day <- as.integer(m[4])
  hour <- as.integer(m[5])
  minute <- as.integer(m[6])
  second <- as.integer(m[7])
  if (month < 1L || month > 12L) {
    return(FALSE)
  }
  if (day < 1L || day > 31L) {
    return(FALSE)
  }
  if (hour > 23L || minute > 59L || second > 60L) {
    return(FALSE)
  }
  # Roundtrip through POSIXct catches impossible dates such as Feb 30.
  # A leap second (60) would roll over, so clamp it for the roundtrip.
  # as.POSIXct() errors (rather than returning NA) on out-of-range components.
  dt <- tryCatch(
    as.POSIXct(
      glue::glue(
        "{stac_fmt_pad(year, 4L)}-{stac_fmt_pad(month)}-{stac_fmt_pad(day)} ",
        "{stac_fmt_pad(hour)}:{stac_fmt_pad(minute)}:",
        "{stac_fmt_pad(min(second, 59L))}"
      ),
      tz = "UTC"
    ),
    error = function(e) NA_real_
  )
  if (is.na(dt)) {
    return(FALSE)
  }
  return(
    as.integer(format(dt, "%Y", tz = "UTC")) == year &&
      as.integer(format(dt, "%m", tz = "UTC")) == month &&
      as.integer(format(dt, "%d", tz = "UTC")) == day &&
      as.integer(format(dt, "%H", tz = "UTC")) == hour &&
      as.integer(format(dt, "%M", tz = "UTC")) == minute
  )
}

# Build an exact comparison key for a validated UTC timestamp (NA if invalid).
# Both accepted offsets ("Z" and "+00:00") denote UTC, so compare calendar
# fields directly. Keeping second 60 distinct places it after 59 and before
# the next minute. numeric_version() compares integer components in order,
# treating missing trailing components as zeros. One component per fractional
# digit preserves arbitrary precision and makes, for example, .1 equal .100.
parse_stac_datetime <- function(x) {
  if (!is_stac_datetime(x)) {
    return(numeric_version(NA_character_))
  }
  m <- regmatches(x, regexec(stac_datetime_pattern, x))[[1]]
  fraction_digits <- strsplit(substring(m[8], 2L), "", fixed = TRUE)[[1]]
  return(numeric_version(paste(c(m[2:7], fraction_digits), collapse = ".")))
}

# Coerce a datetime-ish value to the canonical STAC form: an RFC 3339 UTC
# string ("2023-01-01T00:00:00Z", fractional seconds only when present).
#
# Accepted inputs, so R's native date/time classes work anywhere a STAC
# datetime is taken:
#   * character: passed through after validation (is_stac_datetime())
#   * POSIXct / POSIXlt: converted to UTC — the object's own timezone is
#     honoured, the output is always "Z"
#   * Date: midnight UTC on that day
# NA input becomes NA_character_ (callers decide whether NA is meaningful,
# e.g. an open end of a search range).
as_stac_datetime <- function(x, arg = "datetime") {
  if (is.null(x)) {
    return(NULL)
  }
  if (inherits(x, "Date")) {
    out <- format(as.Date(x), "%Y-%m-%dT00:00:00Z")
    return(ifelse(is.na(x), NA_character_, out))
  }
  if (inherits(x, "POSIXlt")) {
    x <- as.POSIXct(x)
  }
  if (inherits(x, "POSIXct")) {
    out <- rep(NA_character_, length(x))
    ok <- !is.na(x)
    if (any(ok)) {
      out[ok] <- posixct_to_rfc3339(x[ok])
    }
    return(out)
  }
  if (is.character(x)) {
    bad <- !vapply(x, is_stac_datetime, logical(1))
    if (any(bad)) {
      cli::cli_abort(c(
        "{.arg {arg}} must be an RFC 3339 UTC timestamp, POSIXct/POSIXlt, or Date.",
        x = "Invalid value{?s}: {.val {x[bad]}}.",
        i = "Expected e.g. '2023-01-01T00:00:00Z' (a non-UTC offset is not valid STAC 1.1.0)."
      ))
    }
    return(x)
  }
  cli::cli_abort(
    "{.arg {arg}} must be a character RFC 3339 string, POSIXct/POSIXlt, or Date."
  )
}


# Format non-NA POSIXct values as RFC 3339 UTC strings, keeping up to
# microsecond precision (trailing zeros trimmed) only when present.
posixct_to_rfc3339 <- function(x) {
  n <- as.numeric(x) # seconds since epoch, fractional
  whole <- floor(n)
  frac6 <- round((n - whole) * 1e6)
  carry <- frac6 >= 1e6 # rounding pushed the fraction up to a whole second
  whole[carry] <- whole[carry] + 1
  frac6[carry] <- 0L
  out <- format(
    as.POSIXct(whole, origin = "1970-01-01", tz = "UTC"),
    "%Y-%m-%dT%H:%M:%SZ",
    tz = "UTC"
  )
  has_frac <- frac6 > 0
  if (any(has_frac)) {
    fstr <- sub(
      "0+$",
      "",
      formatC(frac6[has_frac], width = 6L, flag = "0", format = "d")
    )
    out[has_frac] <- paste0(sub("Z$", "", out[has_frac]), ".", fstr, "Z")
  }
  return(out)
}


check_named_list <- function(
  x,
  arg,
  allow_null = FALSE,
  allow_empty = TRUE
) {
  if (is.null(x) && allow_null) {
    return(invisible(x))
  }

  if (!is.list(x)) {
    cli::cli_abort(
      "{.arg {arg}} must be {if (allow_null) 'NULL or ' else ''}a named list."
    )
  }
  if (length(x) == 0L) {
    if (!allow_empty) {
      cli::cli_abort("{.arg {arg}} must contain at least one named element.")
    }
    return(invisible(x))
  }

  element_names <- names(x)
  if (
    is.null(element_names) ||
      length(element_names) != length(x) ||
      anyNA(element_names) ||
      any(!nzchar(element_names))
  ) {
    cli::cli_abort(
      "{.arg {arg}} must have a non-empty name for every element."
    )
  }

  duplicated_names <- unique(element_names[duplicated(element_names)])
  if (length(duplicated_names) > 0L) {
    cli::cli_abort(c(
      "{.arg {arg}} must have unique names.",
      x = "Duplicated {?name/names}: {.val {duplicated_names}}."
    ))
  }

  invisible(x)
}
