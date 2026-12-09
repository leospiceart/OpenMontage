---
name: higgsfield-mcp
description: Use the Higgsfield MCP connector (subscription credits) as the generation provider inside an OpenMontage pipeline — Happy Wan, Seedance, Kling video; Nano Banana 3 and GPT Image stills. Use when the user wants to generate through their Higgsfield subscription instead of API keys, or when a production's decision log names `higgsfield_mcp` as provider. Covers model selection, credit quotes, approval, job tracking, download into the project workspace, Backlot events and persistence.
---

# Higgsfield MCP as an OpenMontage generation provider

This is an added custom skill (`extensions.custom_skills: true`). It changes **one thing**: which
call produces an image or a clip during the `assets` stage (and the `sample` sub-stage of `proposal`).
Everything else in `AGENT_GUIDE.md` stays binding: Rule Zero, the pipeline manifest, every stage
director skill, reviewer, checkpoint protocol, approval gates, and the decision-communication contract.

It is **not** a registry tool. `image_selector` / `video_selector` cannot see it, and
`higgsfield_video` (Cloud API keys) is a different path. Never present this route as a native tool.

## 0. Preconditions — check, do not assume

1. Higgsfield connector tools are available (`models_explore`, `balance`, `estimate_video_cost`, `generate_video`, `jobs_wait` …).
   Their prefix varies by session — `mcp__Higgsfield__…` in some, `mcp__<connector-id>__…` in others — and they may be deferred:
   find them by tool name with ToolSearch. If none exist, stop: this route is unavailable.
2. Storage is linked: `OpenMontage/projects` is a symlink into the `OpenMontage-Production` checkout. The
   SessionStart hook (`.claude/hooks/production-storage.sh`) does this when the repository is present and prints
   a `[production-storage]` line. If it printed a WARNING or ERROR, tell the user, attach the repository
   (`add_repo`; if that is refused, the user must start the session with both repositories selected or add the
   storage repository to the environment's Repositories list), clone it beside OpenMontage, and run its
   `scripts/session-start.sh <OpenMontage path>`. Do no production work until storage is linked.
3. Open paid jobs: run `python <storage>/scripts/mcp_asset.py pending`. If anything is listed, resolve it first (section 3a).
4. Read `model_preferences.yaml` in the storage repository. It is the user's standing preference, not approval to spend.
5. `balance` — report credits and plan. If credits cannot cover the plan, say so before any proposal is approved.

## 1. Model selection — never switch without approval

- **Default video model: `happy_wan` (standard Happy Wan).** `video.alternatives` — `happy_wan_prime`,
  `seedance_2_5`, `kling4_0` — are pre-vetted options, **not** permissions: each use needs the user's
  individual authorization, named model by named model, for the specific shots it covers.
  Stills: `image.characters`, `image.environments`, `image.design_and_text`.
- Before proposing, confirm each candidate still exists with `models_explore` (`action: "get"`) and read its
  live limits (durations, resolutions, media roles). The catalog changes; the YAML is a snapshot.
- Present the default with a live quote (`estimate_video_cost` / `estimate_image_cost`). Mention an alternative
  only with the concrete reason it would serve this shot better and its quote; recommend, then wait.
  Log the outcome in `decision_log`:
  - `category: "capability_extension"`, `subject: "Generation provider route"` — selected `higgsfield_mcp`, registry options listed in `options_considered`.
  - `category: "provider_selection"`, `subject: "Video generation model"` (and `"Image generation model"`), with every alternative in `options_considered`.
- **Hard rule:** if the approved model is unavailable, refuses the request, fails, or produces unusable output,
  STOP and escalate per "Escalate Blockers Explicitly". Do not try another model on your own.
  Never pass `model: "auto"`. A changed choice is re-logged under the same `category` + `subject`.
- A higher tier, a higher resolution, or a longer duration than approved is also a change that needs approval,
  because it changes the price.
- `billing.usd_per_credit` stays unset until the user states the real rate. Never estimate or fill it in.

## 2. Spend control

- Quote every request before submitting; quoting is free. Show per-shot credits and the batch total.
- Sample first (one shot), batch only after the sample is approved — same as the manifest's `sample` stage.
- Never set `use_unlim` or `use_free_gens` unless the user explicitly asked for that balance.
- If the user gave a credit ceiling, track the running total from the ledger and stop before exceeding it.
- A billing rejection is a blocker to report, not something to route around.

## 3. Generating one asset — the order is binding

Read the stage director skill and the Layer 3 prompting skill for the chosen model family first
(`.agents/skills/seedance-2-0`, `seedance-2-5`, `ai-video-gen`, `flux-best-practices` as applicable;
`skills/creative/video-gen-prompting.md`, `image-gen-usage.md`). Then, per asset:

1. Write the final prompt to `projects/<id>/artifacts/prompts/<scene_id>.txt`.
2. References: upload local files with `media_upload` → PUT → `media_confirm`, or pass the job id of an earlier
   generation. Respect the model's role rules (for Happy Wan, `start_image` / `end_image` cannot be combined with reference media).
3. Quote.
4. **Record and push the intent before the paid call:**
   `python <storage>/scripts/mcp_asset.py intent --project <id> --scene <scene_id> --model <model> --credits <quote> --prompt-file <path> --params '<json>'`
   It writes the intent to the ledger, commits and pushes it, and prints a `request_id` only after the remote
   confirms it holds the intent. Exit 5 means the intent could not be pushed and was withdrawn: **do not submit**;
   tell the user, fix the push, record the intent again. If it refuses because the scene already has an open
   request, do **not** submit: go to 3a. `--retake` is only for another paid take the user has approved.
5. **Last check, then submit.** Immediately before the paid call run
   `python <storage>/scripts/mcp_asset.py pushed --project <id> --request-id <request_id>` (repeat `--request-id` for a batch).
   Only exit 0 (`PUSHED … Safe to submit`) allows the call. Then submit **one** request with
   `generate_image` / `generate_video`, passing the approved model id explicitly.
   For a batch, record one intent per shot first, run `pushed` for all of them, then submit the batch.
6. **Immediately — before polling, before anything else — persist the job id:**
   `python <storage>/scripts/mcp_asset.py submitted --project <id> --request-id <request_id> --job-id <job_id>`
   It records the job id, commits and pushes. Exit 6 means recorded locally but not pushed: tell the user and run
   `bash <storage>/scripts/save.sh` until it succeeds. Only then continue.
7. Poll with `jobs_wait` (≤ 15 s per call) until terminal.
8. Download the result to `projects/<id>/assets/images|video|audio/<scene_id>_<n>.<ext>`.
   If the download host is refused by the network policy, that is an environment blocker: report the host; do not work around it.
   The job stays `RUNNING` in the ledger, so nothing is lost and nothing is resubmitted.
9. Verify the file (`ffprobe` for video: duration, resolution, audio stream) and look at it (`frame_sampler` / Read) before accepting it.
10. Close the request:
    `python <storage>/scripts/mcp_asset.py finish --project <id> --request-id <request_id> --credits <actual> --output assets/video/<file>`
    (`--failed "<reason>"` for a failed job; add `--credits` only if Higgsfield charged for it).
11. Append the asset to `asset_manifest.json` (schema: `schemas/artifacts/asset_manifest.schema.json`):
    `source_tool: "higgsfield_mcp"`, `provider: "higgsfield"`, `model`, `prompt`, `resolution`, `duration_seconds`,
    `generation_summary` including the job id and credits, and `cost_usd` only when `billing.usd_per_credit` is set.
12. Refresh the `assets` checkpoint `metadata.partial_progress`, then `bash <storage>/scripts/save.sh "<project>: <scene_id> generated"`.

### 3a. After an interruption — never pay twice

`mcp_asset.py pending` (also printed by the SessionStart hook) lists every open request:

- **RUNNING** (job id recorded): the job exists. Resume at step 7 with that job id. Never submit the scene again.
- **IN DOUBT** (intent, no job id): the call may or may not have reached Higgsfield. Do not resubmit. Look for it in the
  account first (`show_generations` / the project folder, matching model, time and prompt). If found, record it with
  `submitted` and resume. If the user confirms it does not exist, close it with
  `abandon --reason "<how it was confirmed>"`; only then may a new intent be recorded.
- On a transport timeout during step 5, treat the request as IN DOUBT. Tell the user what you found either way.

## 4. Backlot

Because `projects/` is the storage checkout, Backlot needs nothing extra. Storyboard cards fill from
`scene_plan × asset_manifest` plus files on disk; the activity feed and "generating" state come from the
events `mcp_asset.py` writes. The spend meter is USD: it shows connector spend only once `usd_per_credit`
is set. Until then, report credits in chat at every gate and say the meter excludes them.

## 5. Persistence

Run `save.sh` after: project init, every checkpoint write, every approved gate, every submitted job id, every
generated asset or batch, and every render. The Stop hook also saves at the end of every turn.

Storage lives on the storage repository's `main` branch only: `session-start.sh` switches its checkout to `main`, and
`save.sh` refuses to push anything else, so the next session always restores this one's work.

`save.sh` never hides a problem. Exit 1 means **not saved or not pushed** — read the message, tell the user
immediately, fix it, and save again before doing more work. Exit 3 means saved, with files over 95 MB stored as
90 MB parts under `<file>.parts/` (checksummed, rebuilt automatically by `session-start.sh`) — tell the user which files.
It refuses to commit anything that looks like a credential, token or signed URL; redact, never bypass.

## Pitfalls

- Treating `model_preferences.yaml` as approval. It is a preference; spending still needs a quote and a yes.
- Silent fallback to the next model after a failure. Forbidden.
- Writing assets outside `projects/<id>/` — invisible to Backlot and not saved.
- Putting any key, token or signed URL into the storage repository or the ledger. Store job ids, not result URLs.
- Submitting before `intent` printed a request id and `pushed` exited 0. An interruption there leaves a paid job with no durable record.
- Polling or downloading before the job id is in the ledger and pushed. An interruption there costs a duplicate paid generation.
- Treating a hook message as noise. `[production-storage]` warnings and errors must be relayed to the user.
- Skipping the manifest entry: the file exists but the board and the compose stage cannot see it.

## Self-check before the assets gate

| Check | Pass condition |
|---|---|
| Provider route and model logged | `capability_extension` + `provider_selection` entries, `user_approved: true` |
| Every paid call quoted and approved | Ledger `quoted_credits` present on every `intent` line |
| Every intent was on the remote before its paid call | In `git log -p` of the ledger, each `intent` line's commit precedes its `submitted` line's commit |
| No open or duplicate requests | `mcp_asset.py pending` exits 0; no scene has two paid takes without `retake: true` |
| Model used = model approved | Ledger `model` matches the latest decision for that subject |
| Assets on disk and in manifest | Each completed ledger line has a manifest entry whose file exists |
| Saved | `git status` clean in storage and pushed |
