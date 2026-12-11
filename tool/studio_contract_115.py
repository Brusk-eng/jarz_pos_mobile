#!/usr/bin/env python3
"""Adds the paid-cycle endpoint section (contract 1.15) to API_CONTRACT.md.

    python tool/studio_contract_115.py <contract_dir>

The generator reads each endpoint's parameters from API_CONTRACT.md (one level
above <contract_dir>). The marketing copy of that file is still at 1.14, so
this script appends the section for the five 1.15 endpoints to a COPY of it.
Shapes, enums and fixtures come from the backend's own contract folder
(jarz_social `studio/paid-cycle` @ 4fae5c6, tests/studio/contract); nothing is
hand-written for them. Delete this script once the marketing API_CONTRACT.md
carries section 3.20.
"""
import sys
from pathlib import Path

if len(sys.argv) < 2:
    sys.exit(__doc__)
MD = Path(sys.argv[1]).resolve().parent / "API_CONTRACT.md"

MD_BLOCK = '''### 3.20 `paid cycle` (v1.15)

#### `paid.creative_decide`  (POST)

- **Function:** `jarz_social.api.studio.paid.creative_decide`
- **Who may call:** F Founder, L Marketing Lead
- **Result:** `Piece`  (fixture `paid.creative_decide.json`)
- **Errors:** `NOT_FOR_ADS`, `REASON_REQUIRED`, `NOT_PERMITTED`
- **Serves:** Ali's call on a ready creative: take, refuse or ask for an edit.

| Parameter | Type | Required | Meaning |
|---|---|---|---|
| `piece_id` | `str` | yes | the piece, in For ads |
| `decision` | `str` | yes | take, refuse or ask_edit |
| `reason` | `str` |  | needed for refuse and ask_edit (5 characters or more) |
| `request_id` | `str` | yes | idempotency key (a UUID) |

#### `pieces.variation_from`  (POST)

- **Function:** `jarz_social.api.studio.pieces.variation_from`
- **Who may call:** F Founder, L Marketing Lead, V Service (studio-bot)
- **Result:** `Piece`  (fixture `pieces.variation_from.json`)
- **Errors:** `NOT_FOUND`, `VALIDATION`
- **Serves:** a new Idea made from a winner.

| Parameter | Type | Required | Meaning |
|---|---|---|---|
| `piece_id` | `str` | yes | the parent |
| `brief` | `str` | yes | what changes |
| `use` | `str` |  | defaults to the parent's |
| `request_id` | `str` | yes | idempotency key (a UUID) |

#### `references.remake`  (POST)

- **Function:** `jarz_social.api.studio.references.remake`
- **Who may call:** F Founder, L Marketing Lead, V Service (studio-bot)
- **Result:** `Piece`  (fixture `references.remake.json`)
- **Errors:** `NOT_FOUND`, `VALIDATION`, `REMAKE_FROM_ORIGINAL`
- **Serves:** a new Idea remade from a competitor original, carrying why it won.

| Parameter | Type | Required | Meaning |
|---|---|---|---|
| `reference_id` | `str` | yes | the competitor reference |
| `why_it_won` | `str` | yes | why the original worked (15 characters or more) |
| `brief` | `str` |  | what to change |
| `use` | `str` |  | Paid only for a static or carousel, Feed + paid for a reel |
| `request_id` | `str` | yes | idempotency key (a UUID) |

#### `results.winning`  (GET)

- **Function:** `jarz_social.api.studio.results.winning`
- **Who may call:** F Founder, L Marketing Lead
- **Result:** `Winning`  (fixture `results.winning.json`)
- **Errors:** `VALIDATION`
- **Serves:** what is winning, grouped.

| Parameter | Type | Required | Meaning |
|---|---|---|---|
| `days` | `int` |  | 30, 60 or 90; default 60 |
| `by` | `str` |  | angle, hook, format, flavour, persona or origin |

#### `results.link_health`  (GET)

- **Function:** `jarz_social.api.studio.results.link_health`
- **Who may call:** F Founder, L Marketing Lead
- **Result:** `LinkHealth`  (fixture `results.link_health.json`)
- **Serves:** which ads miss the piece id in their name.

| Parameter | Type | Required | Meaning |
|---|---|---|---|
| `days` | `int` |  | 1 to 365, default 60 |

'''


t = MD.read_text(encoding="utf-8")
if "### 3.20 `paid cycle`" not in t:
    anchor = "## 4. Coverage"
    assert anchor in t
    MD.write_text(t.replace(anchor, MD_BLOCK + anchor, 1), encoding="utf-8", newline="")
print("contract 1.15 endpoints added to", MD)
