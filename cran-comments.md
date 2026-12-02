## R CMD check results

Checked with `R CMD check --as-cran` on:

* macOS (aarch64), R 4.6.1

There were 0 errors, 0 warnings, and 0 notes (apart from the installed size
info note for the bundled spatial datasets in `inst/extdata`, ~4.8 MB).

## Reverse dependencies

This is a new submission, so there are no reverse dependencies.

## Data and administrative boundaries

Historical 63-unit provincial boundaries (`inst/extdata/provinces_63.rds`) are
derived from public-domain geoBoundaries data (boundary ID VNM-ADM1-63759600).
Current 34-unit provincial and 3,321-unit commune boundaries
(`inst/extdata/provinces.rds` and `inst/extdata/communes.rds`) are derived
from a pinned MIT-licensed community dataset (`vietnamese-provinces-database`),
with current provinces dissolved from the same commune polygons. Transport
infrastructure (`inst/extdata/infrastructure.rds`) and industrial-park geometry
(`inst/extdata/industrial_parks.rds`) are pinned ODbL 1.0 OpenStreetMap
snapshots. All bundled third-party sources and licenses are documented in
`inst/COPYRIGHTS`. The package documentation clearly states that the data are
intended for statistical visualization, not surveying, navigation, or legal
determinations.

