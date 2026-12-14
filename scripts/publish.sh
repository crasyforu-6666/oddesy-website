#!/usr/bin/env bash
# Publishing pipeline for oddesyconsultingandservices.com
#
#   scripts/publish.sh check [new-post-slug ...]   validate posts, build site, check built pages
#   scripts/publish.sh deploy                      push main, then publish public/ to the gh-pages branch
#   scripts/publish.sh ctx                         one-screen briefing for the next run
#   scripts/publish.sh mark "<keyword>" published <slug> | skipped "<reason>"   update the content plan
#
# Commit your changes between "check" and "deploy".
set -euo pipefail
cd "$(dirname "$0")/.."
REPO_URL="https://github.com/crasyforu-6666/oddesy-website"

retry() { local n=0; until "$@"; do n=$((n+1)); [ $n -ge 4 ] && return 1; sleep $((2**n)); done; }

case "${1:-}" in
  check)
    shift
    python3 src/validate.py                      # every post meets the baseline
    if [ "$#" -gt 0 ]; then python3 src/validate.py "$@"; fi   # new posts meet the strict rules
    python3 src/build.py
    python3 src/check_site.py
    ;;
  deploy)
    [ -z "$(git status --porcelain)" ] || { echo "Commit your changes first."; exit 1; }
    retry git pull --rebase -q origin main
    python3 src/build.py >/dev/null && python3 src/check_site.py
    retry git push -q origin HEAD:main
    tmp=$(mktemp -d)
    cp -a public/. "$tmp/"
    (
      cd "$tmp"
      git init -q -b gh-pages
      git config user.name "$(git -C "$OLDPWD" config user.name || echo publisher)"
      git config user.email "$(git -C "$OLDPWD" config user.email || echo publisher@localhost)"
      git add -A
      git commit -q -m "Deploy site $(date -u +%Y-%m-%dT%H:%MZ)"
      retry git push -q -f "$REPO_URL" gh-pages:gh-pages
    )
    rm -rf "$tmp"
    echo "Deployed. GitHub Pages updates within a few minutes."
    ;;
  ctx)
    # One-screen briefing for a scheduled publishing run. PUBLISHING.md stays the full reference.
    python3 - <<'PY'
import json, os, datetime
topics = json.load(open("src/content-plan.json"))["topics"]
todo = [t for t in topics if t.get("status") == "todo"]
pub = sorted((t for t in topics if t.get("status") == "published" and t.get("published")),
             key=lambda t: t["published"])
print("Today (UTC):", datetime.datetime.now(datetime.timezone.utc).date())
print(f"\nNEXT TOPIC ({len(todo)} todo left{'; under 25, replenish per PUBLISHING.md s7' if len(todo) < 25 else ''}):")
if todo:
    t = todo[0]
    for k in ("keyword", "working_title", "category", "intent", "services"):
        print(f"  {k}: {t.get(k, '')}")
    if len(todo) > 1:
        print("  then:", " | ".join(x["keyword"] for x in todo[1:3]))
print("\nLAST 3 PUBLISHED:")
for t in pub[-3:]:
    print(f"  {t['published']}  {t['slug']}")
print("\nEXISTING POSTS (check overlap; skip if heavy):")
print("  " + " ".join(sorted(f[:-5] for f in os.listdir("src/posts") if f.endswith(".html"))))
PY
    cat <<'TXT'

RULES (short form; read PUBLISHING.md sections only when needed)
  - Exactly one post. No design, services-page or settings changes.
  - Research: >=6 searches; read >=4 sources in full yourself, >=2 from SAP.
    Verify every fact; list facts + confirming URL in the final report.
  - Never invent statistics, clients, quotes, prices or salaries.
  - Post: 1,200-2,000 words, >=3 h2, 2-4 FAQs, title <=60, description 110-160,
    2-3 https external sources, >=3 internal links, British English,
    allowed HTML only (see PUBLISHING.md s4). Careers & Logistics may mention
    youronementor.com once.
  - Add one sentence linking to the new post from one related older post
    (do not change that post's updated date).
  - Cannot meet the standard: deploy nothing, revert, say why.
  - Keep tool output short: pipe long output through tail/head.

COMMANDS
  scripts/publish.sh check <slug> 2>&1 | grep -v '^ok' | tail     # repeat until it passes
  scripts/publish.sh mark "<keyword>" published <slug>            # or: mark "<keyword>" skipped "<reason>"
  git add -A src public && git commit -m "Publish blog post: <h1>" # plus the session's trailers
  scripts/publish.sh deploy 2>&1 | tail -1
  curl -s http://oddesyconsultingandservices.com/blog/<slug>/ | grep -o '<title>[^<]*</title>'
TXT
    ;;
  mark)
    # mark "<keyword>" published <slug>   |   mark "<keyword>" skipped "<reason>"
    # Edits only that topic's status line, keeping the file's formatting.
    [ "$#" -eq 4 ] || { echo 'usage: mark "<keyword>" published <slug> | mark "<keyword>" skipped "<reason>"'; exit 1; }
    python3 - "$2" "$3" "$4" <<'PY'
import json, sys, datetime
kw, status, arg = sys.argv[1:]
path = "src/content-plan.json"
lines = open(path).read().split("\n")
key = '"keyword": ' + json.dumps(kw)
start = next((i for i, l in enumerate(lines) if l.strip().rstrip(",") == key), None)
if start is None: sys.exit(f"keyword not found: {kw}")
i = next((j for j in range(start, len(lines)) if lines[j].strip() == '"status": "todo"'), None)
if i is None or any(lines[j].strip().startswith("}") for j in range(start, i)):
    sys.exit("that topic has no todo status line")
ind = lines[i][:len(lines[i]) - len(lines[i].lstrip())]
if status == "published":
    today = datetime.datetime.now(datetime.timezone.utc).date().isoformat()
    new = [f'{ind}"status": "published",', f'{ind}"slug": {json.dumps(arg)},', f'{ind}"published": "{today}"']
elif status == "skipped":
    new = [f'{ind}"status": "skipped",', f'{ind}"reason": {json.dumps(arg)}']
else:
    sys.exit("status must be published or skipped")
lines[i:i+1] = new
text = "\n".join(lines)
json.loads(text)
open(path, "w").write(text)
print("\n".join(l.strip() for l in [lines[start]] + new))
PY
    ;;
  *)
    sed -n '2,9p' "$0"; exit 1 ;;
esac
