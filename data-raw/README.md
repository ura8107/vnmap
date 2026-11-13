# Boundary data build

Run `Rscript data-raw/build_data.R` from the package root to regenerate the
four files under `inst/extdata/`.

## Geometry source

The input file is the simplified GeoJSON for geoBoundaries boundary
`VNM-ADM1-63759600`:

* boundary: Viet Nam ADM1 municipalities and provinces
* represented year: 2008
* source build: 12 December 2023
* license: Public Domain
* upstream URL: <https://www.geoboundaries.org/>

The source contains Ha Tay as a separate unit and Con Dao as a separate
feature. The build assigns Ha Tay to Ha Noi and Con Dao to Ba Ria-Vung Tau,
then constructs the 63-unit layer. The current 34-unit layer is created by
dissolving those geometries according to the merger membership table in
`provinces_34.csv`.

The names and two-digit codes for the current units follow Viet Nam Decision
19/2025/QD-TTg, effective 1 July 2025. Geographic shapes remain derived from
the older source and are therefore suitable for statistical graphics, not
surveying or legal boundary determinations.

## Statistical data

Run `Rscript data-raw/fetch_nso_stats.R` to download the official 2024
province-level tables and regenerate `data/province_stats_2024_63.rda` and
`data/province_stats_2024.rda`. The script uses these General Statistics Office
of Viet Nam PX-Web tables:

* Area, population and population density by province (2024)
* Gross regional domestic product per capita by province (preliminary 2024)

The unaggregated cleaned inputs are retained in
`source/nso_province_stats_2024_63.csv`. The current 34-unit data sum area and
population across merger members, recalculate density, and calculate GRDP per
capita as a population-weighted mean. This preserves implied total GRDP subject
to rounding in the published source values.

## Socio-economic regions

Run `Rscript data-raw/build_regions.R` (base R only, no `sf`) to regenerate
`inst/extdata/regions.rds`. The six socio-economic regions follow the General
Statistics Office of Viet Nam. Region assignments for the historical 63 units
come directly from `regions_63.csv`. Assignments for the current 34 units are
derived: each 2025 unit is placed in the region holding the largest share of
its 2024 population among the former units it absorbed. Several 2025 mergers
crossed regional lines, so this rule is applied deterministically from the
`province_stats_2024_63` population totals.

## Lower-level (ADM2 / ADM3) geographies

### Current commune geography and the 2025 crosswalk

Run `Rscript data-raw/build_communes.R` to regenerate the bundled
`inst/extdata/communes.rds` and the source-compatible
`inst/extdata/provinces.rds`. The build uses a fixed 25 July 2026 community
administrative-code snapshot and fixed-commit GeoJSON derived upstream from
the Viet Nam Administrative Units
Reference Map. The upstream repository distributes its derived dataset under
the MIT License. This is not itself an official legal-boundary dataset. Set
`VNMAP_COMMUNE_GEOMETRY_DIR` to a directory of the 3,321 downloaded GeoJSON
files for an offline deterministic rebuild. Every geometry is validated
against `commune-geometry-md5.csv` before use.

Province polygons are unions of their member communes. Because independently
simplified neighbours can overlap slightly, the build assigns overlaps in
ascending province-code order, verifies that national coverage is unchanged,
within a `1e-8` relative area tolerance, and rejects projected pairwise overlap
slivers larger than 1,000 square metres (well below the 100 m generalization
scale).

The NSO old/new conversion workbook has no redistribution terms established
for this package, so neither the workbook nor an extracted table is bundled.
`download_administrative_crosswalk()` performs an explicit user-requested
download and `administrative_crosswalk()` parses it locally. It exposes the
many-to-many relationships, partial transfers, and differences between the
July 2025 transition table and the July 2026 geometry snapshot without
inventing weights or per-code effective dates.

The bundled commune geometry is simplified to 100 metres for statistical
graphics and package size. It is not a legal boundary or surveying product.

### Historical pre-reform layers

Run `Rscript data-raw/build_adm2.R` (district level) or
`Rscript data-raw/build_adm3.R` (commune level) to generate the optional
`inst/extdata/districts_63.rds` and `inst/extdata/communes_63.rds` layers
returned by `vn_map("districts_63")` and `vn_map("communes_63")`. Both require
`sf` and internet access and read from geoBoundaries Viet Nam ADM2 / ADM3.

Each script assigns every unit to a pre-July-2025 (63-unit) province by spatial
containment of a representative interior point, so the layers carry
`province_code` and `province_en` columns for filtering with the `province`
argument of `vn_map()`.

The July 2025 reform abolished the district tier and merged communes, so both
layers are historical only: they describe units as they existed before
1 July 2025 and are intended for visualizing pre-reform data. They are not
built or bundled by default and are excluded from the package build via
`.Rbuildignore` (the commune layer in particular has many thousands of polygons
and would exceed the CRAN size limit). Commune names are not unique nationwide,
so filter with `province` and join on `province_code` together with the name.

## Industrial parks

Acquisition and classification are separate steps, so the classification can be
revised without re-querying the network.

`sh data-raw/acquire_industrial_parks_osm.sh` writes a dated Overpass snapshot
to `source/osm-industrial-parks-<date>.json.gz` and prints its SHA-256. The
request is a deliberate superset: every named industrial land use, every
feature tagged as an industrial park, and every feature whose name carries a
Vietnamese or English park, zone or cluster designation. It retries across
Overpass mirrors, because the public endpoints reject requests under load with
an HTTP 200 and an HTML body; the script validates the payload before accepting
it. Set `VNMAP_OVERPASS_ENDPOINTS` to override the mirror list and
`VNMAP_SNAPSHOT_DATE` to override the output date.

`Rscript data-raw/build_industrial_parks.R` turns that snapshot into
`inst/extdata/industrial_parks.rds`. Set `VNMAP_OSM_FILE` to read a snapshot
from elsewhere and `VNMAP_SNAPSHOT_DATE` to select a dated one.

The build:

* reads the designation from the name, anchored at the start of the name or at
  an English suffix, so a bus stop called "Tram xe bus KCN Tan Binh" is not a
  park while "KCN Tan Binh" is, and records it as `category`;
* drops features whose tags make them something inside a park - gates, stops,
  fuel stations, banks - and features named for a tenant company, a factory or
  a management board;
* drops features named only by their designation, since they cannot be
  reconciled with the register;
* assembles relation multipolygons from their outer members, repairs
  self-intersecting hand-drawn rings, and validates every geometry;
* joins each feature to both provincial geographies. The two layers come from
  different upstream sources, so a former-province code that is not one of the
  units its current province absorbed in 2025 is replaced by the nearest one
  that is;
* merges the pieces of a single park - phases, expansions, a site split by a
  road - when they share a province, a designation and a canonical name and lie
  within a kilometre, recording `part_count` and `osm_ids`. The base name wins
  over a phase name; the rest become aliases;
* drops nodes naming a street or gate inside a mapped park, identified by the
  park name being a prefix of the node name. A contained node with an unrelated
  name is a neighbouring park with an imprecise boundary and is kept.

Two reviewed files carry decisions no rule can make. Parks mapped under a brand
name with no legal designation ("VSIP III") cannot be admitted automatically
without also admitting the steelworks and power stations that share their tags
and size, so `industrial-parks-include.csv` lists ids to admit with their
category and a reason, and `industrial-parks-exclude.csv` lists ids to reject.
Every unclassified named industrial polygon of at least 50 ha is written to
`industrial-parks-review.csv` for triage rather than guessed at.

OpenStreetMap geometry is used under ODbL 1.0. The official baseline is
`industrial-park-baseline.csv`, which records the Foreign Investment Agency
(Ministry of Finance) figures of 16 November 2025 with their source URL: 478
established parks, 324 in operation, 153 under construction. The generated
`industrial-parks-audit.csv` records mapped coverage against that baseline and
`industrial-parks-province-audit.csv` breaks the mapped records down by current
province and status. `industrial-parks-register.csv` is a readable dump of the
built layer. Missing locations remain explicit coverage gaps rather than being
replaced with province centroids; `industrial_parks(attributes = ...)` is the
supported way for a user to add them.

## Economic and policy zones

`build_economic_zones.R` builds a conservative, evidence-graded catalogue.
Only rows joining the canonical instrument table to a verified direct official
establishment URL are labelled `established`; aggregate-count name
reconciliations remain candidates. Industrial parks remain separate. Coordinates are
derived deterministically with `st_point_on_surface()` from the same bundled
pre-2025 province geometry used elsewhere in vnmap; no legal boundary or exact
site is inferred and no web-map geometry is copied.

`economic-zones-audit.csv` distinguishes current scope and evidence strength:
20 coastal and 26 border-gate rows match current official national counts, but
the names are not claimed as a legally reconciled national register;
the historical national-plan vintage contained 18 coastal zones before two
later establishment decisions. The three-EPZ baseline is explicitly Ho Chi
Minh City-only. Three named high-tech parks are included, but national
high-tech-park completeness is unknown.
Missing zone-level decision dates remain `NA`; evidence dates are separate.
`economic-zone-legal-instruments.csv` normalizes one row per legal document.

## Transport and logistics infrastructure

Run `Rscript data-raw/build_infrastructure.R` to regenerate the bundled
facility points, trunk-network lines and `data-raw/infrastructure-audit.csv`.
The pinned Overpass input and Geofabrik-derived line extract are checksum
validated and redistributed under ODbL 1.0. Acquisition commands and queries
are recorded in `acquire_infrastructure_osm.sh`, `acquire_geofabrik_pbf.sh`,
and `extract_osm_network.R`. The facility response has an OSM base timestamp of
9 July 2026 and was retrieved on 11 August 2026; those dates remain separate in
the output metadata.

The build emits 42 aerodrome entities, 80 neutral port features and 32
border-control entities after normalization. Aerodrome class and possible
commercial service are separate fields. Port features are never promoted to
seaports from `industrial=port` alone. Border posts, control stations and
management offices within 150 metres are grouped with their crossing and kept
as aliases/roles instead of being double counted. Exact OSM nodes, OSM-provided
centres and bounding-box midpoints have distinct location methods. Coastal and
border points within 15 km of the generalized national polygon are retained
with an explicit `country_relation` rather than silently discarded.

Trunk-network ways are generalized to 100 metres for statistical graphics and
package size. Original OSM way IDs and URLs remain available for applications
that require unsimplified geometry; the bundled lines are not for navigation.
The current snapshot contains 7,650 expressway, 22,648 national-highway and
3,739 railway OSM way segments after clipping. A further 195 source ways that
did not intersect the generalized Viet Nam polygon are recorded as excluded in
`infrastructure-network-audit.csv`. Expressways are selected from motorway classes
or `CT` references, national highways from `QL` references, and railways from
rail/construction/proposed/disused/abandoned values. Consequently, untagged or
nonstandard-reference segments are coverage gaps; counts are OSM way segments,
not route counts or official network lengths.
Railway `service` and `usage` tags are retained. Yards, sidings, spurs,
crossovers, industrial and branch lines receive distinct classes; only records
explicitly carrying `usage=main` are called `main_line`. Network rows have no
scalar `province_code`; `province_codes` lists actual polygon intersections.

`infrastructure-audit.csv` is row-level: each source feature is marked
`included`, `duplicate`, or `excluded`, with the reason and retained entity ID.
The current audit contains 154 retained facility entities, eight duplicate
source representations/components, 85 unnamed exclusions and two obvious
non-port exclusions. These are community-mapped features, not an official
register, and no completeness claim is made.

## Industrial-park source records and identity reconciliation

The mapped OSM subset and a full source-row catalogue are separate outputs.
`industrial_park_sources()` includes Invest Vietnam, KCN-KKT discovery and
Vietnam Environment Agency (2023) and a legacy Dong Nai authority web-list
records, both linked and unresolved;
`industrial_park_source_coverage()` counts rows by source, not unique legal parks.
The discovery list includes planned projects. Its records are never added as
established parks merely to make a national count balance.

Reproduce the bundled snapshot offline from the repository root:

```sh
Rscript data-raw/build_industrial_parks.R
Rscript data-raw/reconcile_industrial_parks.R
Rscript tools/build-industrial-park-map.R
```

The reconciliation pins the 10 September 2026 source files under
`source/industrial-park-evidence/`; `manifest.csv` records their SHA-256 hashes.
The old working-tree registry and the independent branch's 309-row CSV are
retained there as evidence. The branch snapshot's geometry dates remain in
`geometry_observed_on`; its older polygons do not replace main's newer geometry.

To acquire a **new** dated snapshot, run
`python3 data-raw/acquire_industrial_park_sources.py`. It retrieves the complete
public feed, every linked official detail page (four simultaneous requests),
and the entire embedded discovery list. An error aborts acquisition instead
of silently dropping a page. Raw HTTP responses are cached under `tmp/` and
only location facts, names and source metadata are retained for distribution.
Before promoting a new snapshot, change the dated paths in the reconciliation
script, inspect changes and update snapshot-count tests. Acquisition alone
does not overwrite the bundled RDS files.

The accepted map gains only named sites corroborated across location sources.
Exact aliases and Roman-number equivalents can match; phases are not removed.
The country/province context is required, and a same-name highway destination
is not treated as the park address. Discovery-derived province assignments
retain `province_source_url` and `province_match_method`. Legal status remains
unverified. Reported coordinates are preserved separately; inconsistent ones
never silently overwrite OSM geometry. Every unresolved row remains in
`industrial-park-unresolved.csv`, with exact-name map candidates where present.

`output/industrial-parks/` contains the map PNG, mapped-site CSV, GeoJSON and
full source catalogue. The map build also regenerates the output README and current Japanese audit
from the bundled data, keeping their counts synchronized.
See `INDUSTRIAL_PARK_SOURCE_AUDIT.md` for counts,
limitations, Git provenance and the unfinished nationwide verification work.

### October 2026 identity review

The 2026-10-15 reconciliation preserves the original source snapshots and adds
an official 32-row Dong Nai web list whose coverage vintage is unspecified.
This is a legacy-province subset, not proof of complete current Dong Nai coverage.
`extract_dong_nai_registry.py` extracts only factual names, IDs, province and
reported establishment years from the explicitly downloaded official list.
`extract_cached_industrial_park_addresses.py tmp/invest-details` separately
extracts and cross-checks the park-general-information address from all 391
cached September detail pages. These addresses are distinct from transport
narratives and developer contact addresses. Inconsistent page sections remain
flagged; reported coordinates never silently overwrite accepted OSM geometry.
New acquisition now saves the address field too. Raw HTML hashes and extraction
receipts are retained; raw pages with contact details stay in ignored `tmp/`.

Individual decisions and unaccepted candidates are pinned in
`source/industrial-park-evidence/reviewed-resolutions-2026-10-15.csv` with evidence
URLs, review dates and reasons. A candidate-only decision supplies no coordinates.
Province-field spelling/abbreviation handling includes Vietnamese city names.
Bare park-name URL slugs never establish a province; only explicit province URL
prefixes do. An original location is not overwritten by a name-only join to a
different province's park. Dedicated address / province-prefix contradictions
block automatic linking.

The map build now requires Python 3 as well as the R dependencies. It runs
`tools/build-industrial-park-resolution-queue.py`, verifies the evidence SHA-256
manifest, and exports every unresolved row, unaccepted name/phase candidates,
all 34 provinces' coverage tasks and changes against the fixed October 14
baseline. The original 1,482 unresolved rows are tracked separately from new
source rows and withdrawn links. Planning-only flags are unverified discovery
claims. The nationwide legal-register verification remains unfinished.
