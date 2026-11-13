# Vietnam industrial-site dataset — reconciled 2026-11-13

Source retrieval dates: 2026-09-10 to 2026-11-13. Geometry observation dates remain separate.

The map covers 430 sites: 307 industrial parks/EPZ, 118 industrial clusters,
and 5 hi-tech parks. This is not a complete verified national legal register.

- `mapped-sites.csv`: every mapped site with WGS84 coordinates and provenance.
- `industrial-parks.geojson`: mapped polygons and locality points.
- `industrial-parks-map.png`: category-colored distribution map.
- `source-catalogue.csv`: all 2,006 source rows, including 1,435 unresolved rows.
- `source-coverage.csv`: linked and unresolved counts for each source.
- `province-source-coverage.csv`: exact row coverage for 34 provinces plus unknown.
- `coordinate-conflicts.csv`: 12 source-coordinate/province conflicts for review.
- `collection-audit.md`: Japanese audit with methods and remaining work.

- `resolution-progress.csv`: progress against the fixed original 1,482 unresolved rows.
- `resolution-changes.csv`: every changed province or map link since the baseline.
- `resolution-queue.csv`: every unresolved row, its next task and unaccepted name candidates.
- `national-coverage-tracker.csv`: all 34 provinces; completeness is not verified.

The catalogue includes Invest Vietnam, KCN-KKT discovery, Vietnam Environment Agency (2023),
a 32-row legacy Dong Nai authority web list, and the official 20-row northern Hung Yen list.
Of the original 1,482 unresolved rows, 75 are now linked and 1407 remain unresolved.
Source rows are not unique parks. Missing coordinates remain missing. Planned
projects and unverified legal status must not be interpreted as operational
parks. OpenStreetMap-derived coordinates/geometry are subject to ODbL 1.0;
retain OpenStreetMap contributor attribution in maps and derived works.

Regenerate these exports and summaries with `Rscript tools/build-industrial-park-map.R`
after rebuilding and reconciling the bundled snapshot. See `data-raw/README.md`.
