# Offline reconciliation of complete source snapshots. Run after
# build_industrial_parks.R. Never turn a national aggregate into missing rows.
library(sf)
library(jsonlite)
library(stringi)
sf_use_s2(FALSE)
root <- "data-raw/source/industrial-park-evidence"
read_chars <- function(file) read.csv(file, colClasses = "character", na.strings = "")
norm <- function(x) {
  x[is.na(x)] <- ""
  x <- tolower(stri_trans_general(x, "Latin-ASCII"))
  trimws(gsub(" +", " ", gsub("[^a-z0-9]+", " ", x)))
}
park_key <- function(x) {
  x <- sub("/.*$", "", x)
  x <- norm(x)
  x <- gsub("\\bviet nam singapore\\b", "vsip", x)
  x <- sub("^.*? - ", "", x)
  x <- sub("^(khu cong nghiep|khu cn|kcn|khu che xuat|kcx|cum cong nghiep|ccn) +", "", x)
  x <- sub(" +(industrial park|industrial zone|export processing zone|industrial cluster)$", "", x)
  roman <- c("i", "ii", "iii", "iv", "v", "vi", "vii", "viii", "ix", "x")
  for (i in seq_along(roman)) x <- gsub(paste0("\\b", roman[i], "\\b"), as.character(i), x)
  x <- gsub("\\b0+([0-9]+)\\b", "\\1", x)
  trimws(x)
}
category <- function(x) {
  x <- norm(x)
  ifelse(grepl("cum cong nghiep|\\bccn\\b", x), "industrial_cluster",
    ifelse(grepl("khu cong nghe cao|\\bkcnc\\b", x), "hi_tech_park",
    ifelse(grepl("khu che xuat|\\bkcx\\b", x), "export_processing_zone",
    ifelse(grepl("khu cong nghiep|\\bkcn\\b", x), "industrial_park", "unclassified"))))
}
parks <- readRDS("inst/extdata/industrial_parks.rds")
# Make this build idempotent: previous supplements are reconstructed from evidence.
parks <- parks[parks$source != "Invest Vietnam + OpenStreetMap", ]
parks$geometry_observed_on <- parks$verified_on
parks$status[parks$attribute_source == "osm" & parks$status == "operational"] <- "unknown"
current <- read_chars("data-raw/provinces_34.csv")
old <- read_chars("data-raw/provinces_63.csv")
members <- strsplit(current$members, "+", fixed = TRUE)
old_to_new <- setNames(rep(current$code, lengths(members)), unlist(members))
province_from_text <- function(text) {
  # Province fields are often Vietnamese-only (not "Ho Chi Minh City").
  # Narrative text is handled separately by province_from_location().
  text <- gsub("\\btp\\.? *hcm\\b", "ho chi minh", norm(text))
  text <- gsub("\\btinh(?=[a-z])", "tinh ", text, perl = TRUE)
  text <- paste0(" ", norm(text), " ")
  labels <- norm(c(old$name_en, old$name_vi, current$name_en, current$name_vi))
  labels <- sub("^thanh pho ", "", labels)
  label_codes <- c(unname(old_to_new[old$code]), unname(old_to_new[old$code]),
                   current$code, current$code)
  # Prefer an explicit label, avoiding accidental cross-word matches such as
  # "huyen Hai Ha, tinh Quang Ninh" being read as the province Ha Tinh.
  labelled <- vapply(labels, function(n) grepl(paste0("\\b(tinh|thanh pho|tp) +", n, "\\b"), text), logical(1))
  if (any(labelled)) {
    codes <- unique(label_codes[labelled])
    return(if (length(codes) == 1L) codes else NA_character_)
  }
  hits <- vapply(labels, function(n) grepl(paste0(" ", n, " "), text, fixed = TRUE), logical(1))
  codes <- unique(label_codes[hits])
  if (length(codes) == 1L) codes else NA_character_
}
province_from_location <- function(text) {
  # Transport corridors mention several provinces that are not the location.
  # Only an explicitly labelled province is used from narrative text.
  text <- norm(text)
  if (grepl("\\b(cac|[0-9]+) tinh\\b", text)) return(NA_character_)
  labels <- norm(c(old$name_en, old$name_vi, current$name_en, current$name_vi))
  codes <- c(unname(old_to_new[old$code]), unname(old_to_new[old$code]),
             current$code, current$code)
  hit <- vapply(labels, function(n) grepl(paste0("\\btinh ", n, "\\b"), text), logical(1))
  found <- unique(codes[hit])
  if (length(found) == 1L) found else NA_character_
}
feed <- fromJSON(fromJSON(file.path(root, "investvietnam-2026-09-10.json"))$d)
location <- read_chars(file.path(root, "investvietnam-locations-2026-09-10.csv"))
addresses <- read_chars(file.path(root, "investvietnam-addresses-2026-09-10.csv"))
stopifnot(nrow(feed) == nrow(location), !anyDuplicated(feed$id), !anyDuplicated(location$source_id),
          setequal(feed$id, location$source_id), !anyDuplicated(addresses$source_id),
          setequal(feed$id, addresses$source_id))
park_address <- addresses$park_address_text[match(feed$id, addresses$source_id)]
address_province <- vapply(park_address, province_from_text, "")
url_province <- vapply(feed$link, function(url) {
  slug <- sub(".*/", "", url)
  if (!grepl("---", slug, fixed = TRUE)) return(NA_character_)
  province_from_text(strsplit(slug, "---", fixed = TRUE)[[1]][1])
}, "")
within_source_conflict <- !is.na(address_province) & !is.na(url_province) &
  address_province != url_province
official_province <- address_province
official_province[is.na(official_province) | within_source_conflict] <-
  url_province[is.na(official_province) | within_source_conflict]
province_method <- ifelse(!is.na(address_province) & !within_source_conflict,
  "official_general_information_address", "official_url_province_prefix")
missing_province <- which(is.na(official_province))
official_province[missing_province] <- vapply(
  location$location_text[match(feed$id[missing_province], location$source_id)], province_from_location, "")
province_method[missing_province] <- "official_labelled_location_narrative"
official <- data.frame(
  source_record_id = paste0("investvietnam-", feed$id), name_vi = feed$title,
  category = category(feed$title),
  province_code = official_province,
  source = "Invest Vietnam", source_url = paste0("https://investvietnam.gov.vn", feed$link),
  retrieved_on = "2026-09-10", stringsAsFactors = FALSE)
official$location_text <- location$location_text[match(feed$id, location$source_id)]
official$reported_longitude <- as.numeric(feed$lng)
official$reported_latitude <- as.numeric(feed$lat)
zero <- official$reported_longitude == 0 | official$reported_latitude == 0
official$reported_longitude[zero] <- official$reported_latitude[zero] <- NA_real_
official$key <- park_key(official$name_vi)
# Several feed titles prefix a province before the actual designation.
official$key <- park_key(sub("^.*?((KCN|Khu công nghiệp|CCN|Cụm công nghiệp) )", "\\1", official$name_vi))
official$province_source_url <- ifelse(is.na(official$province_code), NA_character_, official$source_url)
official$province_match_method <- ifelse(is.na(official$province_code), "unknown", province_method)
# The environment agency's dedicated province column is stronger evidence than
# transport narratives. Only a globally unique exact park name supplies a province.
# Parenthetical phases may be ignored for province evidence, never for identity.
vea <- read_chars(file.path(root, "vea-registry-2023.csv"))
vea$key <- park_key(vea$name_vi)
vea$province_code <- vapply(vea$province_vi, province_from_text, "")
vea$province_method <- "environment_agency_province_column"
for (i in which(is.na(vea$province_code))) {
  vea$province_code[i] <- province_from_location(vea$address[i])
  if (!is.na(vea$province_code[i])) vea$province_method[i] <- "environment_agency_labelled_address"
}
vea$province_key <- park_key(gsub("\\([^)]*\\)", "", vea$name_vi))
province_conflicts <- list()
for (i in seq_len(nrow(official))) {
  h <- which(vea$province_key == official$key[i])
  if (length(h) == 1L && !is.na(vea$province_code[h])) {
    if (is.na(official$province_code[i])) {
      official$province_code[i] <- vea$province_code[h]
      official$province_source_url[i] <- vea$source_url[h]
      official$province_match_method[i] <- paste0("environment_agency_unique_name_",
        sub("^environment_agency_", "", vea$province_method[h]))
    } else if (official$province_code[i] != vea$province_code[h]) {
      # Same names in different provinces are different candidate entities.
      # Never overwrite an explicit original location with a name-only join.
      province_conflicts[[length(province_conflicts) + 1L]] <- data.frame(
        source_record_id = official$source_record_id[i], name_vi = official$name_vi[i],
        source_province_code = official$province_code[i],
        conflicting_province_code = vea$province_code[h],
        source_url = official$source_url[i], conflicting_source_url = vea$source_url[h])
    }
  }
}
discovery <- read_chars(file.path(root, "kcn-kkt-2026-09-10.csv"))
discovery_keys <- park_key(discovery$ten)
discovery_provinces <- vapply(discovery$tinhTen, province_from_text, "")
# Three-source identity corroboration: an official name, a uniquely matching
# discovery province, and the mapped OSM site. This does not verify legal status.
for (i in which(is.na(official$province_code))) {
  h <- which(discovery_keys == official$key[i] & category(discovery$ten) == official$category[i])
  if (length(h) == 1L && !is.na(discovery_provinces[h])) {
    official$province_code[i] <- discovery_provinces[h]
    official$province_source_url[i] <- discovery$source_url[h]
    official$province_match_method[i] <- "unique_discovery_name_province_unverified"
  }
}

branch <- read_chars(file.path(root, "branch-registry-29cc12f.csv"))
branch$key <- park_key(branch$name_vi)
branch$lon <- as.numeric(branch$lon); branch$lat <- as.numeric(branch$lat)
aliases <- function(p) lapply(seq_len(nrow(p)), function(i) unique(park_key(c(
  p$name_vi[i], p$name_en[i], strsplit(ifelse(is.na(p$aliases[i]), "", p$aliases[i]), "|", fixed = TRUE)[[1]]))))
map_keys <- aliases(parks)
lookup <- function(key, province, cat, keys = map_keys, p = parks) {
  which(vapply(keys, function(k) nzchar(key) && key %in% k, logical(1)) &
    (is.na(province) | p$province_code == province) & p$category == cat)
}
official$map_id <- NA_character_
official$match_method <- "unresolved"
for (i in seq_len(nrow(official))) {
  hit <- lookup(official$key[i], official$province_code[i], official$category[i])
  if (length(hit) == 1L && !is.na(official$province_code[i])) {
    official$map_id[i] <- parks$id[hit]
    official$match_method[i] <- "exact_alias_and_source_province"
  } else if (length(hit)) official$match_method[i] <- "review_name_or_province"
}
# The unmerged branch contributes only locality points corroborated by the
# official list and its province. Its older geometry never replaces main.
added <- list()
for (i in which(is.na(official$map_id) & !is.na(official$province_code))) {
  h <- which(branch$key == official$key[i] & branch$province_code == official$province_code[i] &
               branch$category == official$category[i])
  if (length(h) != 1L) next
  b <- branch[h, ]
  refs <- strsplit(b$osm_refs, "|", fixed = TRUE)[[1]]
  osm_ids <- gsub("https://www.openstreetmap.org/([a-z]+)/([0-9]+)", "osm_\\1_\\2", refs)
  existing <- which(vapply(strsplit(parks$osm_ids, "|", fixed = TRUE),
                           function(x) any(x %in% osm_ids), logical(1)))
  if (length(existing)) {
    if (length(existing) == 1L && parks$category[existing] == official$category[i]) {
      official$map_id[i] <- parks$id[existing]
      official$match_method[i] <- "official_name_province_and_shared_osm_reference"
    }
    next
  }
  if (!is.finite(b$lon) || !is.finite(b$lat)) next
  # Reject near-duplicate alternate labels. Review is preferable to counting
  # another name for the same industrial site as an additional park.
  point <- st_sfc(st_point(c(b$lon, b$lat)), crs = 4326)
  d <- as.numeric(st_distance(st_transform(point, 3405), st_transform(parks, 3405)))
  if (any(d < 1000 & parks$category == official$category[i])) next
  id <- osm_ids[1]
  if (id %in% vapply(added, function(x) x$id, "")) next
  new <- parks[1, ]
  new$id <- id; new$name_vi <- official$name_vi[i]; new$name_en <- NA_character_
  new$aliases <- b$name_vi; new$category <- official$category[i]
  new$province_code <- b$province_code; new$province_en <- b$province_en
  new$former_province_code <- b$former_province_code
  new$status <- "unknown"; new$area_ha <- NA_real_; new$developer <- NA_character_; new$website <- NA_character_
  new$geometry_type <- "point"; new$location_accuracy <- "locality"
  new$part_count <- length(osm_ids); new$osm_ids <- paste(osm_ids, collapse = "|")
  new$source <- "Invest Vietnam + OpenStreetMap"; new$source_url <- refs[1]
  new$verified_on <- as.Date("2026-09-10"); new$attribute_source <- "official_name_osm_location"
  new$geometry_observed_on <- as.Date(b$verified_on)
  st_geometry(new) <- point
  added[[length(added) + 1L]] <- new
  official$map_id[i] <- id; official$match_method[i] <- "official_name_province_branch_locality"
}
if (length(added)) parks <- rbind(parks, do.call(rbind, added))
map_keys <- aliases(parks)
# Earlier rows can refer to a locality supplied later in the supplement loop.
# Retry only unique exact matches with a known province; keep ambiguous rows.
for (i in which(is.na(official$map_id) & !is.na(official$province_code))) {
  h <- lookup(official$key[i], official$province_code[i], official$category[i])
  if (length(h) == 1L) {
    official$map_id[i] <- parks$id[h]
    official$match_method[i] <- "exact_alias_and_source_province_after_supplements"
  }
}

discovery_rows <- data.frame(
  source_record_id = paste0("kcn-kkt-", discovery$slug), name_vi = discovery$ten,
  category = category(discovery$ten), province_code = vapply(discovery$tinhTen, province_from_text, ""),
  source = "KCN-KKT discovery (unverified)", source_url = discovery$source_url,
  retrieved_on = discovery$retrieved_on, location_text = discovery$diaDiem,
  reported_longitude = NA_real_, reported_latitude = NA_real_, key = park_key(discovery$ten),
  map_id = NA_character_, match_method = "unresolved",
  province_source_url = discovery$source_url, province_match_method = "discovery_reported_unverified",
  stringsAsFactors = FALSE)
for (i in seq_len(nrow(discovery_rows))) {
  h <- lookup(discovery_rows$key[i], discovery_rows$province_code[i], discovery_rows$category[i])
  if (length(h) == 1L && !is.na(discovery_rows$province_code[i])) {
    discovery_rows$map_id[i] <- parks$id[h]
    discovery_rows$match_method[i] <- "discovery_exact_alias_and_province_not_legal_verification"
  } else if (length(h)) discovery_rows$match_method[i] <- "review_ambiguous"
}
vea_rows <- official[rep(1L, nrow(vea)), ]
vea_rows$source_record_id <- paste0("vea-2023-", vea$source_id)
vea_rows$name_vi <- vea$name_vi
vea_rows$category <- category(vea$name_vi)
vea_rows$category[vea_rows$category == "unclassified"] <- "industrial_park"
vea_rows$province_code <- vea$province_code
vea_rows$source <- "Vietnam Environment Agency (2023)"
vea_rows$source_url <- vea$source_url
vea_rows$retrieved_on <- vea$retrieved_on
vea_rows$location_text <- vea$address
vea_rows$reported_longitude <- vea_rows$reported_latitude <- NA_real_
vea_rows$key <- vea$key
vea_rows$province_source_url <- vea$source_url
vea_rows$province_match_method <- vea$province_method
vea_rows$map_id <- NA_character_
vea_rows$match_method <- "unresolved"
for (i in seq_len(nrow(vea_rows))) {
  h <- lookup(vea_rows$key[i], vea_rows$province_code[i], vea_rows$category[i])
  if (length(h) == 1L && !is.na(vea_rows$province_code[i])) {
    vea_rows$map_id[i] <- parks$id[h]
    vea_rows$match_method[i] <- "environment_agency_exact_alias_and_province"
  }
}
registry <- read_chars(file.path(root, "dong-nai-registry-2026-10-15.csv"))
registry_rows <- official[rep(1L, nrow(registry)), ]
registry_rows$source_record_id <- paste0("dong-nai-", registry$source_id)
registry_rows$name_vi <- registry$name_vi
registry_rows$category <- "industrial_park"
registry_rows$province_code <- "75"
registry_rows$source <- "Dong Nai industrial-zone authority (legacy web list)"
registry_rows$source_url <- registry$source_url
registry_rows$retrieved_on <- registry$retrieved_on
registry_rows$location_text <- NA_character_
registry_rows$reported_longitude <- registry_rows$reported_latitude <- NA_real_
registry_rows$key <- park_key(registry$name_vi)
registry_rows$province_source_url <- registry$list_source_url
registry_rows$province_match_method <- "official_legacy_province_list"
registry_rows$map_id <- NA_character_
registry_rows$match_method <- "unresolved"
for (i in seq_len(nrow(registry_rows))) {
  h <- lookup(registry_rows$key[i], "75", "industrial_park")
  if (length(h) == 1L) {
    registry_rows$map_id[i] <- parks$id[h]
    registry_rows$match_method[i] <- "official_list_exact_alias_and_province"
  }
}
hung_yen <- read_chars(file.path(root, "hung-yen-northern-established-2026-11-13.csv"))
stopifnot(nrow(hung_yen) == 20L, !anyDuplicated(hung_yen$source_id),
          sum(hung_yen$operating_status == "operating") == 10L,
          sum(hung_yen$operating_status == "established_not_operating") == 10L,
          all(hung_yen$source_scope == "northern_hung_yen_only"))
hung_yen_rows <- official[rep(1L, nrow(hung_yen)), ]
hung_yen_rows$source_record_id <- paste0("hung-yen-north-", hung_yen$source_id)
hung_yen_rows$name_vi <- hung_yen$name_vi
hung_yen_rows$category <- "industrial_park"
hung_yen_rows$province_code <- "33"
hung_yen_rows$source <- "Hung Yen industrial-zone authority (northern sector)"
hung_yen_rows$source_url <- hung_yen$source_url
hung_yen_rows$retrieved_on <- hung_yen$retrieved_on
hung_yen_rows$location_text <- NA_character_
hung_yen_rows$reported_longitude <- hung_yen_rows$reported_latitude <- NA_real_
hung_yen_rows$key <- park_key(hung_yen$name_vi)
hung_yen_rows$province_source_url <- hung_yen$source_url
hung_yen_rows$province_match_method <- "official_current_province_northern_sector_list"
hung_yen_rows$map_id <- NA_character_
hung_yen_rows$match_method <- "unresolved"
for (i in seq_len(nrow(hung_yen_rows))) {
  h <- lookup(hung_yen_rows$key[i], "33", "industrial_park")
  if (length(h) == 1L) {
    hung_yen_rows$map_id[i] <- parks$id[h]
    hung_yen_rows$match_method[i] <- "official_sector_list_exact_alias_and_province"
  } else if (length(h)) hung_yen_rows$match_method[i] <- "review_ambiguous"
}
sources <- rbind(official, discovery_rows[names(official)], vea_rows, registry_rows, hung_yen_rows)
sources$province_evidence_conflict <- sources$source_record_id %in%
  vapply(province_conflicts, function(x) x$source_record_id, character(1))
sources$within_source_location_conflict <- sources$source_record_id %in%
  official$source_record_id[within_source_conflict]
sources$park_address_text <- NA_character_
sources$park_address_text[match(official$source_record_id, sources$source_record_id)] <- park_address
sources$map_id[sources$within_source_location_conflict] <- NA_character_
sources$match_method[sources$within_source_location_conflict] <- "within_source_location_conflict_needs_review"
sources$reported_planning_only <- NA
discovery_idx <- match(discovery_rows$source_record_id, sources$source_record_id)
sources$reported_planning_only[discovery_idx] <- tolower(discovery$isPlanningOnly) == "true"
sources$source_scope <- "dated_source_list_not_national_legal_census"
sources$source_scope[sources$source == registry_rows$source[1]] <-
  "legacy_dong_nai_web_list_vintage_unspecified"
sources$source_scope[sources$source == hung_yen_rows$source[1]] <-
  "current_province_northern_sector_only_not_full_merged_province"
sources$source_reported_operating_status <- NA_character_
sources$source_reported_operating_status[
  match(hung_yen_rows$source_record_id, sources$source_record_id)] <- hung_yen$operating_status
sources$identity_evidence_url <- sources$identity_reviewed_on <- sources$identity_review_note <- NA_character_
sources$related_map_ids <- NA_character_
reviews <- read_chars(file.path(root, "reviewed-resolutions-2026-10-15.csv"))
stopifnot(!anyDuplicated(reviews$source_record_id),
          all(reviews$source_record_id %in% sources$source_record_id),
          all(reviews$action %in% c("link", "candidate_only", "province_only")))
for (i in seq_len(nrow(reviews))) {
  j <- match(reviews$source_record_id[i], sources$source_record_id)
  r <- reviews[i, ]
  stopifnot(nzchar(r$evidence_url), nzchar(r$note))
  sources$identity_evidence_url[j] <- r$evidence_url
  sources$identity_reviewed_on[j] <- r$reviewed_on
  sources$identity_review_note[j] <- r$note
  if (r$action == "province_only") {
    stopifnot(is.na(sources$map_id[j]), is.na(r$map_id), r$province_code %in% current$code)
    sources$province_code[j] <- r$province_code
    sources$province_source_url[j] <- r$evidence_url
    sources$province_match_method[j] <- "reviewed_official_table_province_context"
    next
  }
  ids <- strsplit(r$map_id, "|", fixed = TRUE)[[1]]
  stopifnot(all(ids %in% parks$id))
  if (r$action == "candidate_only") {
    stopifnot(is.na(sources$map_id[j]))
    sources$related_map_ids[j] <- r$map_id
    next
  }
  stopifnot(length(ids) == 1L, parks$province_code[match(ids, parks$id)] == r$province_code)
  if (!is.na(r$category)) sources$category[j] <- r$category
  stopifnot(sources$category[j] == parks$category[match(ids, parks$id)])
  sources$map_id[j] <- ids
  if (is.na(sources$province_code[j]) || sources$province_code[j] != r$province_code) {
    sources$province_source_url[j] <- r$evidence_url
    sources$province_match_method[j] <- "reviewed_official_location"
  }
  sources$province_code[j] <- r$province_code
  sources$match_method[j] <- "reviewed_identity_and_location_not_legal_verification"
}
sources$reconciled_on <- "2026-11-13"
sources$coordinate_available <- !is.na(sources$map_id)
sources$legal_status <- "not_verified"
sources$review_status <- ifelse(sources$coordinate_available, "linked_to_mapped_site", "needs_identity_or_location_review")
sources$candidate_map_ids <- NA_character_
sources$candidate_match_method <- NA_character_
for (i in which(!sources$coordinate_available)) {
  h <- lookup(sources$key[i], sources$province_code[i], sources$category[i])
  if (length(h)) {
    sources$candidate_map_ids[i] <- paste(parks$id[h], collapse = "|")
    sources$candidate_match_method[i] <- "exact_name_needs_province_or_identity_review"
  }
}
write.csv(if (length(province_conflicts)) do.call(rbind, province_conflicts) else
  data.frame(source_record_id = character(), name_vi = character(),
    source_province_code = character(), conflicting_province_code = character(),
    source_url = character(), conflicting_source_url = character()),
  "data-raw/industrial-park-province-conflicts.csv", row.names = FALSE, na = "")
sources$longitude <- sources$latitude <- NA_real_
centers <- st_coordinates(st_transform(suppressWarnings(st_point_on_surface(st_transform(parks, 3405))), 4326))
idx <- match(sources$map_id, parks$id)
sources$longitude <- centers[idx, 1]; sources$latitude <- centers[idx, 2]
sources$coordinate_source_url <- parks$source_url[idx]
sources$reported_coordinate_check <- ifelse(is.na(sources$reported_longitude), "not_reported", "unverified_not_used")
has_reported <- which(is.finite(sources$reported_longitude) & !is.na(sources$province_code))
boundaries <- st_transform(readRDS("inst/extdata/provinces.rds"), 4326)
for (i in has_reported) {
  point <- st_sfc(st_point(c(sources$reported_longitude[i], sources$reported_latitude[i])), crs = 4326)
  h <- st_intersects(point, boundaries)[[1]]
  sources$reported_coordinate_check[i] <- if (sources$province_code[i] %in% boundaries$code[h]) "province_consistent_unverified" else "province_conflict_not_used"
}
stopifnot(nrow(sources) == nrow(feed) + nrow(discovery) + nrow(vea) + nrow(registry) + nrow(hung_yen),
          !anyDuplicated(sources$source_record_id),
          !anyDuplicated(parks$id), all(st_is_valid(parks)),
          all(is.na(sources$longitude[!sources$coordinate_available])))
saveRDS(parks, "inst/extdata/industrial_parks.rds", compress = "xz")
saveRDS(sources, "inst/extdata/industrial_park_sources.rds", compress = "xz")
write.csv(sources, "data-raw/industrial-park-sources.csv", row.names = FALSE, na = "")
write.csv(sources[!sources$coordinate_available, ], "data-raw/industrial-park-unresolved.csv", row.names = FALSE, na = "")
audit <- as.data.frame(table(source = sources$source, review_status = sources$review_status))
write.csv(audit, "data-raw/industrial-park-source-coverage.csv", row.names = FALSE)
province_coverage <- do.call(rbind, lapply(unique(sources$source), function(s) {
  do.call(rbind, lapply(c(current$code, "unknown"), function(code) {
    rows <- sources$source == s & if (code == "unknown") is.na(sources$province_code) else
      !is.na(sources$province_code) & sources$province_code == code
    data.frame(source = s, province_code = code,
      province_en = if (code == "unknown") "Unknown" else current$name_en[match(code, current$code)],
      source_records = sum(rows), linked_records = sum(sources$coordinate_available[rows]),
      unresolved_records = sum(!sources$coordinate_available[rows]))
  }))
}))
write.csv(province_coverage, "data-raw/industrial-park-source-province-coverage.csv", row.names = FALSE)
write.csv(st_drop_geometry(parks)[c("id", "name_vi", "name_en", "category", "province_en", "status", "area_ha", "geometry_type", "part_count", "source_url")],
          "data-raw/industrial-parks-register.csv", row.names = FALSE)
in_scope <- parks$category %in% c("industrial_park", "export_processing_zone")
baseline <- read.csv("data-raw/industrial-park-baseline.csv")
total <- baseline$value[baseline$metric == "established_parks"]
write.csv(data.frame(metric = c("official_established_baseline", "mapped_register_records",
  "arithmetic_difference_not_verified_missing", "polygon_records", "point_records",
  "hi_tech_park_records", "industrial_cluster_records", "mapped_area_ha", "official_area_ha"),
  value = c(total, sum(in_scope), total - sum(in_scope),
    sum(in_scope & parks$geometry_type == "polygon"), sum(in_scope & parks$geometry_type == "point"),
    sum(parks$category == "hi_tech_park"), sum(parks$category == "industrial_cluster"),
    round(sum(parks$area_ha[in_scope], na.rm = TRUE)), baseline$value[baseline$metric == "established_area_ha"])),
  "data-raw/industrial-parks-audit.csv", row.names = FALSE)
pa <- aggregate(rep(1L, nrow(parks)[1])[in_scope],
  list(province_code = parks$province_code[in_scope], province_en = parks$province_en[in_scope], status = parks$status[in_scope]), sum)
names(pa)[4] <- "mapped_records"
write.csv(pa, "data-raw/industrial-parks-province-audit.csv", row.names = FALSE)
dir.create("output/industrial-parks", recursive = TRUE, showWarnings = FALSE)
st_write(parks, "output/industrial-parks/industrial-parks.geojson", delete_dsn = TRUE, quiet = TRUE)
write.csv(sources, "output/industrial-parks/source-catalogue.csv", row.names = FALSE, na = "")
write.csv(province_coverage, "output/industrial-parks/province-source-coverage.csv", row.names = FALSE)
write.csv(sources[sources$reported_coordinate_check == "province_conflict_not_used", ],
          "output/industrial-parks/coordinate-conflicts.csv", row.names = FALSE, na = "")
print(audit)
cat("Additional corroborated locality points:", length(added), "\n")
print(table(sources$reported_coordinate_check))
