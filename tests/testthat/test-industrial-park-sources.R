test_that("source records are conserved and unresolved locations are not invented", {
  x <- industrial_park_sources()
  expect_equal(anyDuplicated(x$source_record_id), 0L)
  expect_equal(nrow(x), 2006L)
  expect_equal(sum(x$source == "Invest Vietnam"), 391L)
  expect_equal(sum(x$source == "KCN-KKT discovery (unverified)"), 1260L)
  expect_equal(sum(x$source == "Vietnam Environment Agency (2023)"), 303L)
  expect_equal(sum(x$source == "Dong Nai industrial-zone authority (legacy web list)"), 32L)
  hung_yen <- x[x$source == "Hung Yen industrial-zone authority (northern sector)", ]
  expect_equal(nrow(hung_yen), 20L)
  expect_equal(sum(hung_yen$source_reported_operating_status == "operating"), 10L)
  expect_equal(sum(hung_yen$source_reported_operating_status == "established_not_operating"), 10L)
  expect_true(all(hung_yen$source_scope ==
    "current_province_northern_sector_only_not_full_merged_province"))
  # Explicit province fields take precedence over travel descriptions.
  quang_chau <- x[x$source_record_id == "investvietnam-23", ]
  expect_equal(nrow(quang_chau), 1L)
  expect_equal(quang_chau$source, "Invest Vietnam")
  expect_equal(quang_chau$province_code, "24")
  expect_equal(quang_chau$province_match_method,
    "official_general_information_address")
  unresolved <- industrial_park_sources(mapped = FALSE)
  expect_true(all(is.na(unresolved$longitude) & is.na(unresolved$latitude)))
  expect_true(all(is.na(unresolved$map_id)))
  linked <- industrial_park_sources(mapped = TRUE)
  expect_true(all(is.finite(linked$longitude) & is.finite(linked$latitude)))
  expect_equal(nrow(unresolved) + nrow(linked), nrow(x))
  coverage <- industrial_park_source_coverage()
  expect_equal(coverage$source_records, coverage$linked_records + coverage$unresolved_records)
  expect_true(all(coverage$distinct_linked_map_sites <= coverage$linked_records))
  expect_error(industrial_park_sources(mapped = NA), "mapped")
  expect_error(industrial_park_sources(mapped = 1), "mapped")
  expect_error(industrial_park_sources(source = "invented"), "Unknown source")
  # A highway from Hanoi to Hoa Binh does not place Binh Phu in Hanoi.
  road_description <- x[x$source_url == "https://investvietnam.gov.vn/vi/kcn.pd/khu-cong-nghiep-binh-phu.html", ]
  expect_false(any(road_description$coordinate_available))
})

test_that("source identity review preserves distinct provinces, sites and phases", {
  x <- industrial_park_sources()
  row <- function(id) x[match(id, x$source_record_id), ]
  # Dai Kim in the Bac Ninh feed must not become the Ha Tinh namesake.
  expect_equal(row("investvietnam-1")$province_code, "24")
  expect_equal(row("vea-2023-144")$province_code, "42")
  expect_true(row("investvietnam-1")$within_source_location_conflict)
  expect_false(row("investvietnam-1")$coordinate_available)
  # Quang Chau's destination port in Quang Ninh is not its park address.
  expect_equal(row("investvietnam-23")$province_match_method, "official_general_information_address")
  expect_equal(row("investvietnam-23")$map_id, "osm_way_806896214")
  expect_equal(row("investvietnam-414")$province_code, "22")
  expect_equal(row("investvietnam-506")$province_code, "25")
  expect_equal(row("vea-2023-141")$province_code, "46")
  expect_equal(row("vea-2023-142")$province_match_method, "environment_agency_labelled_address")
  expect_equal(row("investvietnam-97")$map_id, "osm_way_182515009")
  # The merger puts two different Tan Binh parks in the same current province.
  expect_equal(row("vea-2023-213")$map_id, "osm_way_790553092")
  expect_equal(row("vea-2023-230")$map_id, "osm_way_1052673995")
  expect_equal(row("investvietnam-337")$province_code, "75")
  expect_equal(row("investvietnam-337")$map_id, "osm_way_583464298")
  # A plausible spelling correction is not enough to accept a polygon.
  expect_false(row("investvietnam-214")$coordinate_available)
  expect_equal(row("investvietnam-214")$related_map_ids, "osm_way_795539563")
  expect_false(row("investvietnam-10")$coordinate_available)
  expect_false(identical(row("kcn-kkt-kcn-ham-kiem-ii")$map_id, "osm_way_924401530"))
  # Planning flags remain source claims, separately from legal verification.
  expect_equal(sum(x$reported_planning_only, na.rm = TRUE), 167L)
  expect_true(all(x$legal_status == "not_verified"))
  reviewed <- !is.na(x$identity_reviewed_on)
  expect_true(all(nzchar(x$identity_evidence_url[reviewed])))
  expect_true(all(nzchar(x$identity_review_note[reviewed])))
  expect_true(all(is.na(x$longitude[!x$coordinate_available])))
})

test_that("linked source coordinates come from the indicated mapped site", {
  skip_if_not_installed("sf")
  x <- industrial_park_sources(mapped = TRUE)
  parks <- industrial_parks(category = NULL, crs = 4326)
  expect_true(all(x$map_id %in% parks$id))
  expect_true(all(x$coordinate_source_url == parks$source_url[match(x$map_id, parks$id)]))
  points <- sf::st_as_sf(x, coords = c("longitude", "latitude"), crs = 4326)
  distance <- sf::st_distance(sf::st_transform(points, 3405),
    sf::st_transform(parks[match(x$map_id, parks$id), ], 3405), by_element = TRUE)
  expect_true(all(as.numeric(distance) < 5))
})

test_that("land-use tags do not assert operational status", {
  skip_if_not_installed("sf")
  parks <- industrial_parks(category = NULL)
  expect_false(any(parks$status[parks$attribute_source == "osm"] == "operational"))
})
