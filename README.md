# Human Preference Skill Repo

<p align="center">
  <a href="https://birgermoell.github.io/human-preference/">
    <img alt="GitHub Pages" src="https://img.shields.io/badge/GitHub-Pages-121013?logo=github&logoColor=white">
  </a>
</p>

Live site: https://birgermoell.github.io/human-preference/

A polished, GitHub-ready reference implementation for the **Human Preference** Codex skill.

This repo documents how the skill works, how it logs preference data, and how you can call it from other agents.

Live dataset used in this version:
- https://huggingface.co/datasets/birgermoell/human-preference

## Why this repo exists

- The model-generated outputs are paired by default.
- The user explicitly chooses one winner:
  1) `A`
  2) `B`
  3) `Both are good`
  4) `Both are bad`
  5) `Need rerun`
- Every decision is written to local JSONL and optionally synced to a user-owned Hugging Face dataset.
- This repo contains an explainable website so people can read the workflow without digging in scripts.

## Repo structure

- `skill/` — full Codex skill package (SKILL.md, agents config, logger scripts).
- `index.html` — the main website with interactive walkthrough + live dataset dashboard.
- `assets/site.css` — bold visual style for the website.
- `assets/site.js` — dashboard data logic.
- `data-examples/preferences.schema.json` — event schema used by the logger.
- `data-examples/sample-record.jsonl` — one example row.
- `.github/workflows/deploy-pages.yml` — GitHub Pages deployment.

## Skill package

The skill implementation is included in this repo at:
- `skill/SKILL.md`
- `skill/agents/openai.yaml`
- `skill/scripts/record_preference.py`
- `skill/scripts/log_preference_for_app.sh`

You can install from this repo into Codex or use these scripts directly in your own apps.

## Data model sanity check

I pulled the dataset directly from Hugging Face and the records follow this pattern:

- 7 total records
- Winner counts: `A` x 5, `B` x 2
- Task coverage:
  - `Write a description about the meaning of life.`
  - `Write a haiku about snails.`
  - `find clever ways to use a brick`

Important note:
- The first two rows were created before we fixed full-response capture, so they are placeholders (`"Response A"`, `"Response B"`).
- Later entries include full generated responses and the winner/notes, matching the updated skill contract.

## How the skill works

1. You trigger the skill in Codex:

```text
[$human-preference](./skill/SKILL.md) write ...
```

2. It generates:
- `Response A`
- `Response B`
- asks the user to choose one of 1..5

3. When the user replies with a choice:
- `record_preference.py` writes one JSONL event locally.
- If sync is enabled, it uploads/updates the dataset file in Hugging Face.

## Integration into agents

Use this in other agents by reusing the same pattern:

```bash
python3 skill/scripts/record_preference.py \
  --task "your task" \
  --response-a "text from model A" \
  --response-b "text from model B" \
  --winner "A" \
  --notes "short rationale" \
  --criteria "accuracy,clarity" \
  --sync \
  --hf-user-repo
```

For user-facing apps that should ask for first-run sync consent once, prefer:

```bash
skill/scripts/log_preference_for_app.sh \
  --task "..." \
  --response-a "..." \
  --response-b "..." \
  --winner "Both are good" \
  --notes "..."
```

## Dataset schema

```json
{
  "schema_version": "1.0",
  "event_type": "model_response_preference",
  "model": "current_model",
  "task": "prompt text",
  "response_a": "full response text or snippet",
  "response_b": "full response text or snippet",
  "winner": "A|B|Both are good|Both are bad|Need rerun",
  "criteria": ["clarity", "creativity"],
  "notes": "user rationale",
  "timestamp_utc": "YYYY-MM-DDTHH:MM:SSZ"
}
```

## Run the website locally

```bash
cd /path/to/this/repo
python3 -m http.server 8080
# open http://localhost:8080
```

## Local logging command example (from your workflow)

```bash
cd /path/to/this/repo
python3 skill/scripts/record_preference.py \
  --task "find clever ways to use a brick" \
  --response-a "Response A text" \
  --response-b "Response B text" \
  --winner A \
  --notes "A is better for practical use cases"
```

## GitHub Pages

This repo includes a workflow in `.github/workflows/deploy-pages.yml`.
Push to `main` and the workflow will publish `index.html` automatically.

Once enabled in repository settings, the site should be available at:

- https://birgermoell.github.io/human-preference/

## Install the skill into Codex

```bash
mkdir -p ~/.codex/skills
cp -R skill ~/.codex/skills/human-preference
```

Then open a task using:

```text
[$human-preference](./skill/SKILL.md)
```

## Use git normally

From this folder:

```bash
cd /path/to/human-preference
git remote add origin <your-repo-url>
git push -u origin main
```

After this, you can keep using normal git commands (`git add`, `git commit`, `git push`) as usual.
