"""Extract factual name/ID rows from the legacy Dong Nai official web list.

Usage: python3 data-raw/extract_dong_nai_registry.py downloaded-page.html
Download https://dnieza.dongnai.gov.vn/Pages/kcn.aspx explicitly first.
The list's coverage/vintage is unspecified; it is not a 2026 province census.
"""
import csv
import re
import sys
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import urljoin

URL = "https://dnieza.dongnai.gov.vn/Pages/kcn.aspx"


class Registry(HTMLParser):
    def __init__(self):
        super().__init__()
        self.rows = []
        self.cells = None
        self.text = None
        self.link = ""

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "tr":
            self.cells, self.link = [], ""
        elif tag == "td" and self.cells is not None:
            self.text = []
        elif tag == "a" and "idKCN=" in attrs.get("href", ""):
            self.link = urljoin(URL, attrs["href"])

    def handle_data(self, data):
        if self.text is not None:
            self.text.append(data)

    def handle_endtag(self, tag):
        if tag == "td" and self.text is not None:
            self.cells.append(" ".join("".join(self.text).split()))
            self.text = None
        elif tag == "tr" and self.cells is not None:
            if self.link:
                if len(self.cells) != 6:
                    raise ValueError("Changed official table schema")
                self.rows.append(dict(
                    source_id=re.search(r"idKCN=(\d+)", self.link)[1],
                    name_vi=self.cells[1], province_vi="Đồng Nai",
                    reported_establishment_year=self.cells[3],
                    source_url=self.link, list_source_url=URL,
                    source_date="", retrieved_on="2026-10-15",
                    source_scope="legacy_dong_nai_web_list_vintage_unspecified"))
            self.cells = None


if __name__ == "__main__":
    parser = Registry()
    parser.feed(Path(sys.argv[1]).read_text(encoding="utf-8-sig"))
    assert len(parser.rows) == 32
    assert len({r["source_id"] for r in parser.rows}) == 32
    destination = Path("data-raw/source/industrial-park-evidence/dong-nai-registry-2026-10-15.csv")
    with destination.open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(parser.rows[0]), lineterminator="\n")
        writer.writeheader()
        writer.writerows(parser.rows)
    print(f"Saved {len(parser.rows)} official source rows to {destination}")
