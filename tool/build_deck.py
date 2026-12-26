"""Check the manually researched episode records and regenerate companion files."""
import json
from pathlib import Path
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parents[1]
deck = json.loads((ROOT / 'assets/deck.json').read_text(encoding='utf8'))
questions = []
lines = [
    '# Episode answer key', '',
    'The prompts use original wording. The linked US Family Feud recaps by Game Show Newsnet supply the survey topics, answer groups and reported counts. Selected groups are shortened for family play. Reported votes and game points are shown separately.', '',
]
for i, board in enumerate(deck, 1):
    url = urlparse(board['source'])
    assert url.scheme == 'https' and url.hostname in {
        'gameshownewsnet.com', 'www.gameshownewsnet.com'
    } and url.path.startswith('/shortshots/'), board['source']
    prompt = board['question'].strip()
    assert prompt and prompt not in questions, prompt
    questions.append(prompt)
    rows = board['answers']
    assert 3 <= len(rows) <= 8 and len(dict(rows)) == len(rows), prompt
    votes = [n for _, n in rows]
    assert all(isinstance(n, int) and n > 0 for n in votes) and sum(votes) <= 100, prompt
    assert votes == sorted(votes, reverse=True), prompt
    lines.extend([f"## {i}. {prompt}", '',
                  f"{board['topic']} · [{board['metric']}]({board['source']})",
                  '', '| Group | Votes | Game points |', '| --- | ---: | ---: |'])
    for label, n in rows:
        first = votes.index(n)
        points = 10 * (len(rows) - first) - 5 * (votes.count(n) - 1)
        lines.append(f'| {label} | {n} | {points} |')
    lines.append('')
assert len(questions) >= 7
(ROOT / 'assets/prompts.txt').write_text('\n'.join(questions) + '\n', encoding='utf8')
(ROOT / 'SURVEYS.md').write_text('\n'.join(lines), encoding='utf8')
print(f'{len(questions)} verified-format boards from {len(set(b["source"] for b in deck))} recaps')
