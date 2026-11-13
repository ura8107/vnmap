"""Reproducible triage, not automatic identity or legal-status adjudication.

Run after reconcile_industrial_parks.R. Every unresolved source row is kept.
Name groups and fuzzy matches are research leads, not counts of legal parks.
"""
import csv
import difflib
import hashlib
import re
import unicodedata
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "output/industrial-parks"


def read(path):
    with (ROOT / path).open(encoding="utf-8-sig") as stream:
        return list(csv.DictReader(stream))


def write(name, rows):
    with (OUTPUT / name).open("w", encoding="utf-8", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(rows[0]), lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


def key(text):
    text = unicodedata.normalize("NFKD", text.lower().replace("đ", "d"))
    text = re.sub(r"[^a-z0-9]+", " ", text.encode("ascii", "ignore").decode()).strip()
    text = re.sub(r"^(khu cong nghiep|khu cn|kcn|khu che xuat|kcx|cum cong nghiep|ccn) +", "", text)
    text = re.sub(r" +(industrial park|industrial zone|industrial cluster)$", "", text)
    for i, roman in enumerate("i ii iii iv v vi vii viii ix x".split(), 1):
        text = re.sub(rf"\b{roman}\b", str(i), text)
    return re.sub(r"\b0+([0-9]+)\b", r"\1", text)


for entry in read("data-raw/source/industrial-park-evidence/manifest.csv"):
    path = ROOT / "data-raw/source/industrial-park-evidence" / entry["file"]
    assert hashlib.sha256(path.read_bytes()).hexdigest() == entry["sha256"], entry["file"]
sources = read("data-raw/industrial-park-sources.csv")
parks = read("output/industrial-parks/mapped-sites.csv")
baseline = read("data-raw/source/industrial-park-evidence/resolution-baseline-2026-10-14.csv")
by_id = {r["source_record_id"]: r for r in sources}
assert len(by_id) == len(sources)
assert all(r["source_record_id"] in by_id for r in baseline)
park_ids = {r["id"] for r in parks}
assert all(not r["map_id"] or r["map_id"] in park_ids for r in sources)
assert all(not r["longitude"] and not r["latitude"] for r in sources if not r["map_id"])
groups = defaultdict(list)
for row in sources:
    groups[(row["province_code"], row["category"], row["key"])].append(row)
park_keys = {r["id"]: [key(n) for n in [r["name_vi"], r["name_en"], *r["aliases"].split("|")] if n]
             for r in parks}
queue = []
for row in sources:
    if row["map_id"]:
        continue
    assert row["coordinate_available"] == "FALSE"
    candidates = []
    if row["province_code"]:
        for park in parks:
            if park["province_code"] != row["province_code"] or park["category"] != row["category"]:
                continue
            name = key(row["name_vi"])
            score = max(difflib.SequenceMatcher(None, name, n).ratio() for n in park_keys[park["id"]])
            if score >= 0.82:
                differs = re.findall(r"\b\d+\b", name) != re.findall(r"\b\d+\b", park_keys[park["id"]][0])
                candidates.append((score, park["id"], differs))
    candidates.sort(key=lambda x: (-x[0], x[1]))
    exact = [i for i in row["candidate_map_ids"].split("|") if i]
    if row["within_source_location_conflict"] == "TRUE":
        reason = "within_source_location_conflict"
    elif row["province_evidence_conflict"] == "TRUE":
        reason = "conflicting_province_evidence"
    elif not row["province_code"]:
        reason = "province_unknown"
    elif len(exact) > 1:
        reason = "ambiguous_exact_name"
    elif exact:
        reason = "exact_name_requires_review"
    elif row["reported_planning_only"] == "TRUE":
        reason = "reported_planning_only_unverified"
    elif row["category"] == "unclassified":
        reason = "category_unclassified"
    elif candidates:
        reason = "similar_name_requires_review"
    else:
        reason = "no_accepted_geometry"
    others = groups[(row["province_code"], row["category"], row["key"])]
    queue.append(dict(
        source_record_id=row["source_record_id"], source=row["source"], name_vi=row["name_vi"],
        province_code=row["province_code"], category=row["category"], task_reason=reason,
        priority=1 if row["source"] != "KCN-KKT discovery (unverified)" else 2,
        source_url=row["source_url"], source_retrieved_on=row["retrieved_on"],
        reported_planning_only=row["reported_planning_only"],
        park_address_text=row["park_address_text"], location_text=row["location_text"],
        exact_candidate_map_ids=row["candidate_map_ids"],
        reviewed_related_map_ids=row["related_map_ids"],
        fuzzy_candidate_map_ids="|".join(x[1] for x in candidates[:3]),
        fuzzy_candidate_scores="|".join(f"{x[0]:.3f}" for x in candidates[:3]),
        fuzzy_phase_or_number_differs="|".join(str(x[2]) for x in candidates[:3]),
        same_key_source_record_ids="|".join(r["source_record_id"] for r in others if r is not row),
        identity_review_note=row["identity_review_note"], legal_status=row["legal_status"]))
queue.sort(key=lambda r: (r["priority"], r["province_code"] or "zz", r["task_reason"], r["source_record_id"]))
assert len(queue) == sum(not r["map_id"] for r in sources)
write("resolution-queue.csv", queue)
write("resolution-task-counts.csv", [dict(task_reason=k, source_records=v)
      for k, v in sorted(Counter(r["task_reason"] for r in queue).items())])

changes = []
for before in baseline:
    after = by_id[before["source_record_id"]]
    if not before["map_id"] and after["map_id"]:
        change = "previously_unresolved_now_linked"
    elif before["map_id"] and not after["map_id"]:
        change = "previous_link_withdrawn"
    elif before["map_id"] != after["map_id"]:
        change = "map_link_changed"
    elif before["province_code"] != after["province_code"]:
        change = "province_changed"
    else:
        continue
    changes.append(dict(source_record_id=after["source_record_id"], name_vi=after["name_vi"], change=change,
        previous_map_id=before["map_id"], current_map_id=after["map_id"],
        previous_province_code=before["province_code"], current_province_code=after["province_code"],
        match_method=after["match_method"], province_match_method=after["province_match_method"],
        evidence_url=after["identity_evidence_url"] or after["province_source_url"],
        reviewed_on=after["reconciled_on"]))
write("resolution-changes.csv", changes)
original_unresolved = [r for r in baseline if not r["map_id"]]
original_remaining = sum(not by_id[r["source_record_id"]]["map_id"] for r in original_unresolved)
new_rows = [r for r in sources if r["source_record_id"] not in {r["source_record_id"] for r in baseline}]
metrics = dict(
    baseline_source_rows=len(baseline), baseline_unresolved_rows=len(original_unresolved),
    baseline_unknown_province_rows=sum(not r["province_code"] for r in baseline),
    original_unresolved_now_linked=len(original_unresolved)-original_remaining,
    original_unresolved_still_unresolved=original_remaining,
    prior_links_withdrawn=sum(r["change"] == "previous_link_withdrawn" for r in changes),
    map_links_changed=sum(r["change"] == "map_link_changed" for r in changes),
    new_source_rows=len(new_rows), new_source_rows_linked=sum(bool(r["map_id"]) for r in new_rows),
    new_source_rows_unresolved=sum(not r["map_id"] for r in new_rows),
    current_source_rows=len(sources), current_linked_rows=sum(bool(r["map_id"]) for r in sources),
    current_unresolved_rows=len(queue), current_unknown_province_rows=sum(not r["province_code"] for r in sources),
    source_reported_planning_only_rows=sum(r["reported_planning_only"] == "TRUE" for r in sources))
write("resolution-progress.csv", [dict(metric=k, value=v) for k, v in metrics.items()])

research = read("data-raw/industrial-park-official-roster-research.csv")
research_by_province = {r["province_code"]: r for r in research}
national = []
for province in read("data-raw/provinces_34.csv"):
    code = province["code"]
    subset = [r for r in sources if r["province_code"] == code]
    research_row = research_by_province.get(code, {})
    national.append(dict(province_code=code, province_en=province["name_en"],
        mapped_sites=sum(r["province_code"] == code for r in parks),
        source_rows=len(subset), unresolved_source_rows=sum(not r["map_id"] for r in subset),
        official_roster_url=research_row.get("source_url", ""),
        roster_acquisition_status=research_row.get("acquisition_status", "not_acquired"),
        roster_scope=research_row.get("scope", ""),
        roster_source_date=research_row.get("source_date", ""),
        national_completeness_verified="FALSE", official_established_park_count="",
        next_action=research_row.get("next_action", "Acquire dated full current-province legal roster and resolve sites individually")))
assert len(national) == 34
write("national-coverage-tracker.csv", national)
print(metrics)
