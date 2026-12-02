.infra_types <- c("port", "aerodrome", "border_control", "expressway",
                  "national_highway", "railway")
.infra_statuses <- c("operational", "under_construction", "planned",
                     "disused", "abandoned", "unknown")

.filter_infrastructure <- function(x, type = NULL, status = NULL,
                                   province = NULL, include = NULL,
                                   class = NULL, service = NULL,
                                   geometry = c("any", "point", "line"),
                                   crs = vnmap_crs(), validate_vocab = TRUE) {
  geometry <- match.arg(geometry)
  if (!is.null(type)) {
    bad <- setdiff(type, .infra_types)
    if (length(bad)) {
      stop("Unknown infrastructure type: ", paste(bad, collapse = ", "), call. = FALSE)
    }
  }
  if (!is.null(status)) {
    bad <- setdiff(status, .infra_statuses)
    if (length(bad)) {
      stop("Unknown infrastructure status: ", paste(bad, collapse = ", "), call. = FALSE)
    }
  }
  if (!is.null(class)) {
    if (!"infrastructure_class" %in% names(x)) {
      stop("This snapshot does not contain facility subclasses.", call. = FALSE)
    }
    if (isTRUE(validate_vocab)) {
      known <- unique(x$infrastructure_class)
      bad <- setdiff(class, known)
      if (length(bad)) {
        stop("Unknown infrastructure class: ", paste(bad, collapse = ", "), call. = FALSE)
      }
    }
  }
  if (!is.null(service)) {
    if (!"service_type" %in% names(x)) {
      stop("`data` has no `service_type` column.", call. = FALSE)
    }
    if (isTRUE(validate_vocab)) {
      known <- unique(x$service_type)
      bad <- setdiff(service, known)
      if (length(bad)) {
        stop("Unknown infrastructure service: ", paste(bad, collapse = ", "), call. = FALSE)
      }
    }
  }
  if (!is.null(type)) x <- x[x$infrastructure_type %in% type, , drop = FALSE]
  if (!is.null(status)) x <- x[x$status %in% status, , drop = FALSE]
  if (!is.null(class)) x <- x[x$infrastructure_class %in% class, , drop = FALSE]
  if (!is.null(service)) x <- x[x$service_type %in% service, , drop = FALSE]
  if (!is.null(province)) {
    x <- .filter_infrastructure_province(x, province)
  }
  if (!is.null(include)) {
    keys <- .vn_valid_keys(include)
    if (!length(keys)) {
      x <- x[FALSE, , drop = FALSE]
    } else {
      aliases <- if ("aliases" %in% names(x)) x$aliases else rep("", nrow(x))
      alias_hit <- .vn_match_aliases(aliases, keys)
      id_hit <- .vn_key(x$id) %in% keys
      vi_hit <- if ("name_vi" %in% names(x)) .vn_key(x$name_vi) %in% keys else rep(FALSE, nrow(x))
      en_hit <- if ("name_en" %in% names(x)) .vn_key(x$name_en) %in% keys else rep(FALSE, nrow(x))
      keep <- (!is.na(id_hit) & id_hit) | (!is.na(vi_hit) & vi_hit) |
        (!is.na(en_hit) & en_hit) | alias_hit
      x <- x[keep, , drop = FALSE]
    }
  }
  gt <- tolower(as.character(sf::st_geometry_type(x)))
  if (geometry == "point") x <- x[gt %in% c("point", "multipoint"), , drop = FALSE]
  if (geometry == "line") x <- x[gt %in% c("linestring", "multilinestring"), , drop = FALSE]
  if (!nrow(x)) stop("No infrastructure matched the requested filters.", call. = FALSE)
  sf::st_transform(x, crs)
}

#' Obtain transport and logistics infrastructure
#'
#' @param type Optional values among `"port"`, `"aerodrome"`,
#'   `"border_control"`, `"expressway"`, `"national_highway"`, and `"railway"`.
#' @param status Optional lifecycle status. Supported values are
#'   `"operational"`, `"under_construction"`, `"planned"`, `"disused"`,
#'   `"abandoned"`, and `"unknown"`.
#' @param class Optional facility subclass, such as `"military_aerodrome"`,
#'   `"fishing_port"`, `"rail_yard"`, or `"rail_siding"`.
#' @param service Optional service classification, such as
#'   `"commercial_service_candidate"`, `"service=yard"`, or `"usage=main"`.
#' @param province Optional current province names or codes.
#' @param include Optional infrastructure IDs or names.
#' @param geometry `"any"`, `"point"`, or `"line"`.
#' @param crs Output CRS.
#' @return An `sf` object containing point and line geometry.
#' @details Coordinates are a pinned ODbL OpenStreetMap snapshot, not an
#'   official register. Status is classified only when lifecycle tags state it;
#'   otherwise it is `"unknown"`. No legal opening date is inferred.
#'   `"aerodrome"` does not imply scheduled commercial service, and `"port"`
#'   does not imply a seaport. Consult `infrastructure_class`, `status_source`,
#'   `location_accuracy`, and the retained raw OSM tag columns.
#'
#'   Trunk lines come from the checksum-pinned Geofabrik Vietnam OSM extract.
#'   They are generalized to 100 metres for statistical graphics. Lifecycle
#'   status is never inferred from road class or map presence.
#'   Facility aliases and nearby border-control components are reconciled to
#'   entity IDs. Points just outside generalized land geometry are retained only
#'   within 15 km and identified in `country_relation`.
#'   `province_code` is a scalar nearest-parent code for points only. It is `NA`
#'   for lines, whose intersected parents are listed in pipe-delimited
#'   `province_codes`. Province filtering always uses geometry intersection;
#'   the point code is only a fallback for flagged near-boundary facilities.
#' @source OpenStreetMap contributors, Open Database License (ODbL) 1.0,
#'   <https://www.openstreetmap.org/copyright>. The facility snapshot has OSM
#'   base timestamp 9 July 2026 and retrieval date 11 August 2026. Network lines
#'   use the checksum-pinned Geofabrik Viet Nam extract dated 10 August 2026.
#' @examples
#' if (requireNamespace("sf", quietly = TRUE)) {
#'   infrastructure(type = "aerodrome", province = "Ha Noi")
#' }
#' @export
infrastructure <- function(type = NULL, status = NULL, province = NULL,
                           include = NULL, class = NULL, service = NULL,
                           geometry = c("any", "point", "line"),
                           crs = vnmap_crs()) {
  geometry <- match.arg(geometry)
  if (!requireNamespace("sf", quietly = TRUE)) {
    stop("Package 'sf' is required to load infrastructure geometry. ",
         "Install it with install.packages(\"sf\").", call. = FALSE)
  }
  file <- system.file("extdata", "infrastructure.rds", package = "vnmap")
  if (!nzchar(file)) stop("Bundled infrastructure data could not be found.", call. = FALSE)
  x <- readRDS(file)
  .filter_infrastructure(x, type = type, status = status, province = province,
                         include = include, class = class, service = service,
                         geometry = geometry, crs = crs, validate_vocab = TRUE)
}

.filter_infrastructure_province <- function(x, province) {
  code <- province_code(province)
  selected <- vn_map(include = code, crs = sf::st_crs(x))
  spatial_hit <- lengths(sf::st_intersects(
    sf::st_geometry(x), sf::st_geometry(selected))) > 0L
  gt <- tolower(as.character(sf::st_geometry_type(x)))
  point <- gt %in% c("point", "multipoint")
  assigned_hit <- if ("province_code" %in% names(x))
    point & !is.na(x$province_code) & x$province_code %in% code else rep(FALSE, nrow(x))
  x[spatial_hit | assigned_hit, , drop = FALSE]
}

#' Add infrastructure to a ggplot map
#' @inheritParams infrastructure
#' @param data Optional infrastructure `sf` object.
#' @param point_colour,line_colour Colours for points and lines.
#' @param point_size,line_width Sizes for points and lines.
#' @param mapping Optional aesthetics. When omitted, facility points use shape
#'   and network lines use linetype to distinguish `infrastructure_type`.
#' @param inherit.aes Whether to inherit aesthetics from the parent plot.
#' @param show.legend Whether this layer should appear in legends.
#' @param na.rm Whether missing values are silently removed.
#' @return A list of ggplot2 layers.
#' @examples
#' if (requireNamespace("sf", quietly = TRUE)) {
#'   plot_vnmap() + geom_infrastructure(type = c("aerodrome", "port"))
#' }
#' @export
geom_infrastructure <- function(data = NULL, type = NULL, status = NULL,
                                province = NULL, include = NULL, class = NULL,
                                service = NULL,
                                geometry = c("any", "point", "line"),
                                crs = vnmap_crs(), point_colour = "#2166ac",
                                line_colour = "#4d4d4d", point_size = 1.8,
                                line_width = 0.5, mapping = NULL,
                                inherit.aes = FALSE, show.legend = NA, na.rm = FALSE) {
  geometry <- match.arg(geometry)
  if (is.null(data)) {
    data <- infrastructure(type, status, province, include,
                           class, service, geometry, crs)
  } else {
    if (!requireNamespace("sf", quietly = TRUE)) {
      stop("Package 'sf' is required to plot infrastructure geometry. ",
           "Install it with install.packages(\"sf\").", call. = FALSE)
    }
    if (!inherits(data, "sf")) stop("`data` must be an sf object.", call. = FALSE)
    data <- .filter_infrastructure(data, type = type, status = status,
                                   province = province, include = include,
                                   class = class, service = service,
                                   geometry = geometry, crs = crs,
                                   validate_vocab = FALSE)
  }
  gt <- tolower(as.character(sf::st_geometry_type(data)))
  points <- data[gt %in% c("point", "multipoint"), , drop = FALSE]
  lines <- data[gt %in% c("linestring", "multilinestring"), , drop = FALSE]
  layers <- list()
  line_mapping <- if (is.null(mapping) && "infrastructure_type" %in% names(lines))
    ggplot2::aes(linetype = .data$infrastructure_type) else if (is.null(mapping)) ggplot2::aes() else mapping
  point_mapping <- if (is.null(mapping) && "infrastructure_type" %in% names(points))
    ggplot2::aes(shape = .data$infrastructure_type) else if (is.null(mapping)) ggplot2::aes() else mapping
  if (nrow(lines)) layers <- c(layers, list(ggplot2::geom_sf(
    data = lines, mapping = line_mapping, inherit.aes = inherit.aes, colour = line_colour,
    linewidth = line_width, show.legend = show.legend, na.rm = na.rm)))
  if (nrow(points)) layers <- c(layers, list(ggplot2::geom_sf(
    data = points, mapping = point_mapping, inherit.aes = inherit.aes, colour = point_colour,
    size = point_size, show.legend = show.legend, na.rm = na.rm)))
  layers
}
