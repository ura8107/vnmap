"""Extract actual park-address fields from the pinned 391 cached detail pages.

python3 data-raw/extract_cached_industrial_park_addresses.py tmp/invest-details
No network requests; record original snapshot and new extraction dates separately.
"""
import hashlib
import html
import json
import re
import sys
from pathlib import Path

sys.dont_write_bytecode = True
from acquire_industrial_park_sources import ParkAddressParser, write_csv

root = Path('data-raw/source/industrial-park-evidence')
feed = json.loads(json.loads((root / 'investvietnam-2026-09-10.json').read_text())['d'])
rows = []
for item in feed:
    data = (Path(sys.argv[1]) / (item['id'] + '.html')).read_bytes()
    text = data.decode('utf-8-sig')
    parser = ParkAddressParser()
    parser.feed(text)
    assert parser.matches == 1, item['id']
    address = ' '.join(' '.join(parser.text).split())
    # Independent extraction for this simple, non-nested address field.
    other = re.findall(r'<div\b[^>]*id="[^"]*_ucProductDetail_tendvdp"[^>]*>(.*?)</div>', text, re.S)
    assert len(other) == 1, item['id']
    assert address == ' '.join(html.unescape(re.sub('<[^>]+>', '', other[0])).split()), item['id']
    rows.append(dict(source_id=item['id'], park_address_text=address,
        source_url='https://investvietnam.gov.vn' + item['link'],
        input_snapshot='2026-09-10', extracted_on='2026-10-15',
        raw_html_sha256=hashlib.sha256(data).hexdigest()))
assert len(rows) == 391 and len({r['source_id'] for r in rows}) == 391
write_csv(root / 'investvietnam-addresses-2026-09-10.csv', rows)
print({'rows': len(rows), 'nonempty_park_addresses': sum(bool(r['park_address_text']) for r in rows)})
