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

1. Higgsfield connector tools are loaded (`mcp__Higgsfield__models_explore`). If not, stop: this route is unavailable.
2. Storage is linked: `OpenMontage/projects` is a symlink into the `OpenMontage-Production` checkout.
   If not, attach that repository and run its `scripts/session-start.sh <OpenMontage path>`.
3. Read `model_preferences.yaml` in the storage repository. It is the user's standing preference, not approval to spend.
4. `mcp__Higgsfield__balance` — report credits and plan. If credits cannot cover the plan, say so before any proposal is approved.

## 1. Model selection — never switch without approval

- Video preference order comes from `model_preferences.yaml` (`video.preferred`, then `video.alternatives`).
  Stills: `image.characters`, `image.environments`, `image.design_and_text`.
- Before proposing, confirm each candidate still exists with `models_explore` (`action: "get"`) and read its
  live limits (durations, resolutions, media roles). The catalog changes; the YAML is a snapshot.
- Present the shortlist with a live quote for each (`estimate_video_cost` / `estimate_image_cost`), recommend one,
  and wait. Log the outcome in `decision_log`:
  - `category: "capability_extension"`, `subject: "Generation provider route"` — selected `higgsfield_mcp`, registry options listed in `options_considered`.
  - `category: "provider_selection"`, `subject: "Video generation model"` (and `"Image generation model"`), with every alternative in `options_considered`.
- **Hard rule:** if the approved model is unavailable, refuses the request, fails, or produces unusable output,
  STOP and escalate per "Escalate Blockers Explicitly". Do not try the next model in the list on your own.
  Never pass `model: "auto"`. A changed choice is re-logged under the same `category` + `subject`.
- A higher tier of the same family (for example `happy_wan` → `happy_wan_prime`), a higher resolution, or a longer
  duration than approved is also a change that needs approval, because it changes the price.

## 2. Spend control

- Quote every request before submitting; quoting is free. Show per-shot credits and the batch total.
- Sample first (one shot), batch only after the sample is approved — same as the manifest's `sample` stage.
- Never set `use_unlim` or `use_free_gens` unless the user explicitly asked for that balance.
- If the user gave a credit ceiling, track the running total from the ledger and stop before exceeding it.
- On a transport timeout, do not resubmit: the job may exist. Check with `jobs_wait` using the returned job id first.
- A billing rejection is a blocker to report, not something to route around.

## 3. Generating one asset

Read the stage director skill and the Layer 3 prompting skill for the chosen model family first
(`.agents/skills/seedance-2-0`, `seedance-2-5`, `ai-video-gen`, `flux-best-practices` as applicable;
`skills/creative/video-gen-prompting.md`, `image-gen-usage.md`). Then, per asset:

1. Write the final prompt to `projects/<id>/artifacts/prompts/<scene_id>.txt`.
2. References: upload local files with `media_upload` → PUT → `media_confirm`, or pass the job id of an earlier
   generation. Respect the model's role rules (for Happy Wan and Wan 3.0, `start_image` cannot be combined with reference media).
3. Quote, then log the start:
   `python <storage>/scripts/mcp_asset.py start --project <id> --scene <scene_id> --model <model> --credits <quote> --prompt-file <path> --params '<json>'`
4. Submit with `generate_image` / `generate_video` (batch tools for independent shots), passing the approved model id explicitly.
5. Poll with `jobs_wait` (≤ 15 s per call) until terminal.
6. Download the result URL to `projects/<id>/assets/images|video|audio/<scene_id>_<n>.<ext>`.
   If the download host is refused by the network policy, that is an environment blocker: report the host; do not work around it.
7. Verify the file (`ffprobe` for video: duration, resolution, audio stream) and look at it (`frame_sampler` / Read) before accepting it.
8. Log the finish:
   `python <storage>/scripts/mcp_asset.py finish --project <id> --scene <scene_id> --model <model> --credits <actual> --job-id <job> --output assets/video/<file>`
   (use `--failed "<reason>"` for a failed job; failed jobs are logged with 0 credits unless Higgsfield charged them).
9. Append the asset to `asset_manifest.json` (schema: `schemas/artifacts/asset_manifest.schema.json`):
   `source_tool: "higgsfield_mcp"`, `provider: "higgsfield"`, `model`, `prompt`, `resolution`, `duration_seconds`,
   `generation_summary` including the job id and credits, and `cost_usd` only when `billing.usd_per_credit` is set.
10. Refresh the `assets` checkpoint `metadata.partial_progress`, then run `<storage>/scripts/save.sh "<project>: <scene_id> generated"`.

## 4. Backlot

Because `projects/` is the storage checkout, Backlot needs nothing extra. Storyboard cards fill from
`scene_plan × asset_manifest` plus files on disk; the activity feed and "generating" state come from the
events `mcp_asset.py` writes. The spend meter is USD: it shows connector spend only once `usd_per_credit`
is set. Until then, report credits in chat at every gate and say the meter excludes them.

## 5. Persistence

Run `save.sh` after: project init, every checkpoint write, every approved gate, every generated asset or batch,
and every render. A turn must not end with unsaved project changes. Files over 95 MB are skipped and listed
in `OVERSIZE.txt`; tell the user when that happens.

## Pitfalls

- Treating `model_preferences.yaml` as approval. It is a preference; spending still needs a quote and a yes.
- Silent fallback to the next model after a failure. Forbidden.
- Writing assets outside `projects/<id>/` — invisible to Backlot and not saved.
- Putting any key, token or signed URL into the storage repository or the ledger. Store job ids, not result URLs.
- Skipping the manifest entry: the file exists but the board and the compose stage cannot see it.

## Self-check before the assets gate

| Check | Pass condition |
|---|---|
| Provider route and model logged | `capability_extension` + `provider_selection` entries, `user_approved: true` |
| Every paid call quoted and approved | Ledger `quoted_credits` present for each `submitted` line |
| Model used = model approved | Ledger `model` matches the latest decision for that subject |
| Assets on disk and in manifest | Each completed ledger line has a manifest entry whose file exists |
| Saved | `git status` clean in storage and pushed |
