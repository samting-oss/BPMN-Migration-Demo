# Camunda → Orkes migration demo kit: "Auto Claim"

A ready-to-run demo that moves a real Camunda 7 process to Orkes Conductor in three steps:

| Step | Version | What happens | How |
|---|---|---|---|
| **Structure first** | `auto_claim` v1 | The Camunda BPMN is imported into Orkes. Diagram, branches, parallel steps and the human task come across | Orkes UI **Import BPMN**, or `scripts/import_bpmn.sh` |
| **Logic next** | `auto_claim` v2 | Groovy scripts and conditions are ported, and a parity check proves Orkes behaves exactly like Camunda, so it's safe to switch over | `scripts/load_backup.sh mirror` + `scripts/parity_check.sh` |
| **Modernize** | `auto_claim` v3 | HTTP with retries, an LLM triage step, and a human review form that shows the AI's reasoning | `scripts/load_backup.sh modernized` |

![Auto Claim process in Camunda Modeler](camunda/auto_claim.jpeg)

The process is an auto insurance **First Notice of Loss**. Validate the policy; run a fraud check and a damage estimate in parallel; auto-approve small, clean claims; send everything else to an adjuster, who approves (payout) or denies (denial letter).

Built for the Orkes webinar *Don't Get Stuck on Legacy BPM*. The minute-by-minute script is in [docs/run-of-show.md](docs/run-of-show.md).

---

## What's in the box

| Path | What |
|---|---|
| `docker-compose.yml`, `docker/` | Camunda 7.24 CE (Run distribution) on **http://localhost:8081** |
| `camunda/auto_claim.bpmn` | The "legacy" process: Groovy script tasks, parallel fork/join, 2 exclusive gateways, a user task with a form |
| `camunda/seed/claims.json` | 3 test claims (auto-approve / adjuster approves / suspicious → denied) and the adjuster's decision for each |
| `orkes/auto_claim_mirror.json` | **v2**: 1:1 port of the Camunda logic on the imported structure |
| `orkes/auto_claim_modernized.json` | **v3**: HTTP + retries, LLM triage, AI-assisted review |
| `orkes/prompts/claim_triage.json` | Prompt template for the LLM step |
| `orkes/forms/claim_review_basic.json` | v2 adjuster form (mirrors the Camunda Tasklist form) |
| `orkes/forms/claim_adjuster_review.json` | v3 adjuster form (shows the AI summary, risk, signals and rationale) |
| `orkes/probe/` | Raw importer output, for reference (what Import BPMN produces) |
| `scripts/import_bpmn.sh` | Import a `.bpmn` file into Orkes, or pull it straight from Camunda with `--from-camunda` |
| `scripts/load_backup.sh` | Load v2 (`mirror`) or v3 (`modernized`), plus the prompt and forms |
| `scripts/parity_check.sh` | Run the seed claims through Camunda **and** Orkes and compare path + results |
| `docs/run-of-show.md` | Demo script: timings, click path, talk track, recovery |

---

## Prerequisites

**On your machine**
- Docker (with Compose)
- `bash`, `curl`, `jq`
- [Camunda Modeler](https://camunda.com/download/modeler/) (optional, to show the BPMN on screen)
- Outbound internet access. Validate Policy calls `https://orkes-api-tester.orkesconductor.com/api` from both Camunda and Orkes.

**On the Orkes cluster**
- Orkes Conductor **v5.0.1 or later** (BPMN import). Tested on v5.5.11.
- An **application access key** (key ID + secret). Its application must be able to create workflows, prompt templates and user forms, and start workflows. On a demo cluster, the Admin role is simplest.
- For v3 only: an **AI integration named `OpenAI` with the model `gpt-4o-mini`** enabled, and the application allowed to use it. Using a different provider or model? See [Adapting the kit](#adapting-the-kit).

---

## Setup (about 10 minutes)

### 1. Start Camunda

```bash
docker compose up -d
```

The first run builds the image and takes a minute or two. Port 8081 is used because 8080 is often taken by a local Conductor. Then open http://localhost:8081/camunda/app/welcome/default/ and log in as **demo / demo**.

### 2. Deploy the legacy process to Camunda

```bash
curl -F deployment-name=auto_claim -F data=@camunda/auto_claim.bpmn \
  http://localhost:8081/engine-rest/deployment/create
```

Check: Tasklist → **Start process** lists *Auto Claim (FNOL)*.

> Camunda keeps its data in an in-container H2 database. **`docker compose down` wipes it**, so redeploy after every restart.

### 3. Give the scripts your Orkes credentials

Pick one option.

**A. Environment variables**

```bash
export ORKES_SERVER_URL=https://<your-cluster>.orkesconductor.io/api
export ORKES_KEY_ID=<key id>
export ORKES_KEY_SECRET=<key secret>
```

**B. A Conductor CLI profile.** If you already have `~/.conductor-cli/config-<name>.yaml` (with `server`, `auth-key`, `auth-secret`):

```bash
export ORKES_PROFILE=<name>
```

You can also pass `--profile <name>` to any script instead. The scripts swap the key for a token on each run and never print secrets.

### 4. Load the Orkes assets and rehearse

This loads the prompt template, both forms, and the v2 mirror under a **scratch name**, so your real `auto_claim` stays untouched:

```bash
scripts/load_backup.sh mirror --name demo_auto_claim_mirror --version 1
```

Expected output:

```
✓ prompt template 'claim_triage'
✓ user form 'claim_adjuster_review' v1
✓ user form 'claim_review_basic' v1
✓ workflow 'demo_auto_claim_mirror' v1 (mirror)
```

### 5. Verify: parity check

```bash
scripts/parity_check.sh --workflow demo_auto_claim_mirror
```

This runs the 3 seed claims through Camunda and Orkes, completes the adjuster step the same way in both, and compares the results. It should end with:

```
✅ PARITY: Orkes matches Camunda on every claim
```

### 6. Verify: AI step (optional, needs the LLM integration)

```bash
scripts/load_backup.sh modernized --name demo_auto_claim_modernized --version 1
```

Run `demo_auto_claim_modernized` from the Orkes UI with the CLM-1003 input below. The **AI Claim Triage** task should output `fraudRisk: HIGH` and a list of fraud signals, and the run should stop at the **Adjuster Review** human task.

You're ready. Delete the `demo_*` workflows when you're done rehearsing (Orkes UI → Definitions → Workflows).

---

## Running the demo

The full talk track is in [docs/run-of-show.md](docs/run-of-show.md). The short version:

1. **Legacy.** In Camunda Modeler, open `camunda/auto_claim.bpmn` and show the Groovy in *Validate Policy* and *Rules-based Fraud Check*. In Tasklist, start a claim. In Cockpit, show the token waiting at *Adjuster Review*.
   > Cockpit CE only shows **running** instances. Use a claim that goes to review (CLM-1002), not one that auto-approves.
2. **Structure first (v1).** In Orkes, go to Definitions → Workflow, use the dropdown next to *Define workflow* → **Import BPMN**, upload `camunda/auto_claim.bpmn`, and save. The workflow name comes from the file name: `auto_claim`.
3. **Logic next (v2).**

   ```bash
   scripts/load_backup.sh mirror
   ```

   ```bash
   scripts/parity_check.sh --version 2
   ```

4. **Modernize (v3).** Either make the edits live in the UI (add the LLM task, switch the form), or load the finished version:

   ```bash
   scripts/load_backup.sh modernized
   ```

5. **Run v3** with the suspicious claim. Open the AI output, then deny the claim in Task Inbox.

**Inputs for the Orkes "Run workflow" dialog:**

```json
{
  "claimId": "CLM-1003",
  "policyNumber": "POL-90044",
  "claimAmount": 23900,
  "incidentDescription": "Car was stolen overnight and found burned two days later. No witnesses. Policy was upgraded to full coverage last week. Would prefer a cash settlement.",
  "incidentDate": "2026-12-11"
}
```

The other two claims are in `camunda/seed/claims.json`. Drop the `scenario`, `expectedPath` and `adjusterApproves` fields when pasting. Keep `claimAmount` a plain number.

**Expected results**

| Claim | Camunda / v2 | v3 (AI) |
|---|---|---|
| CLM-1001: $1,850, rear-ended | Auto-approved → PAID $1,702 | AI: LOW risk → auto-approved, no human |
| CLM-1002: $14,200, truck ran a red light | Adjuster → approve → PAID $13,064 | AI: MEDIUM severity, LOW risk → adjuster |
| CLM-1003: $23,900, stolen and burned | Fraud score 100 → adjuster → DENIED | AI: HIGH risk, ~4 signals, DENY_SUGGESTED → adjuster denies |

The LLM's wording changes from run to run; the risk levels were stable in testing.

---

## Script reference

All scripts accept `--profile <name>` or use the environment variables from step 3. Run any script with `-h` for help.

```bash
# Import a BPMN file (workflow name = file name, or --name)
scripts/import_bpmn.sh camunda/auto_claim.bpmn [--name my_name] [--no-overwrite]

# Pull the deployed process straight from Camunda's REST API and import it
scripts/import_bpmn.sh --from-camunda auto_claim [--camunda-url http://localhost:8081/engine-rest]

# Load v2 or v3 (+ prompt + forms). Defaults to name auto_claim and the version in the JSON
scripts/load_backup.sh mirror|modernized [--name my_name] [--version N]

# Compare Camunda and Orkes on the seed claims (exits 1 on any difference)
scripts/parity_check.sh [--workflow auto_claim] [--version 2] [--claims camunda/seed/claims.json]
```

Notes:
- `--no-overwrite` exits with code 2 if the workflow already exists. The server returns an empty result rather than an error in that case.
- `parity_check.sh` needs the process deployed in Camunda (setup step 2). It starts real instances in both engines and completes the adjuster step for you.

---

## Adapting the kit

| You want to… | Change |
|---|---|
| Use a different LLM integration or model | In `orkes/auto_claim_modernized.json`, the `ai_triage_ref` task: `llmProvider` and `model`. In `orkes/prompts/claim_triage.json`: `integrations` (format `"<integration>:<model>"`). Then rerun `load_backup.sh`. |
| Assign the review task to someone | Both workflows ship with `"assignments": []`, so the task is unassigned. Add an entry to `__humanTaskDefinition.assignments`, e.g. `{"assignee": {"user": "<group>", "userType": "EXTERNAL_GROUP"}, "slaMinutes": 1440}`. Or set it in the UI. |
| Add or change test claims | Edit `camunda/seed/claims.json`. `adjusterApproves` is the decision the parity check makes for claims that go to review. |
| Migrate your own BPMN | `scripts/import_bpmn.sh your.bpmn`, then use `orkes/auto_claim_mirror.json` as the pattern for the logic: workflow inputs from the start form, Groovy → INLINE JavaScript, JUEL conditions → `graaljs` SWITCH expressions, `joinOn` filled in, user-task form → user form template. |
| Camunda on another host or port | Set `CAMUNDA_URL=http://host:port/engine-rest` for `parity_check.sh` / `import_bpmn.sh`. |

### What the importer does and doesn't convert
Tested on v5.5.11. Details are in the run-of-show.

- **Converts:** parallel gateways → `FORK_JOIN`/`JOIN`; nested exclusive gateways → `SWITCH`; user tasks → `HUMAN`; end events → `TERMINATE`.
- **Leaves for you:**
  - Script bodies: script tasks become INLINE placeholders.
  - Gateway conditions: the switch always takes the default branch.
  - Start-form fields become no workflow inputs.
  - User-task form and assignee are dropped.
  - JOIN `joinOn` is left empty.
  - Multi-instance loops become a plain task.

So the imported v1 runs, but every claim ends up denied. That's expected; it's the point of "logic next".

---

## Reset and cleanup

- **Before a demo:** delete `auto_claim` (all versions) in the Orkes UI so the live import starts fresh. There's a one-line reset command in the run-of-show pre-flight list.
- **Camunda:** `docker compose down` stops it and wipes all data. `docker compose up -d` starts it again; then redeploy (setup step 2).
- **Running instances:** leftover Camunda instances clutter Cockpit. Count them with:

  ```bash
  curl -s 'http://localhost:8081/engine-rest/process-instance/count?processDefinitionKey=auto_claim'
  ```

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `error: could not get a token` | Wrong server URL (it must end in `/api`, or the script adds it), or a wrong key/secret |
| `ORKES_SERVER_URL: set ORKES_SERVER_URL or pass --profile` | No credentials. Do setup step 3 |
| AI task fails: *"must contain the word 'json'"* | OpenAI JSON mode needs "json" in the input messages. Keep the `messages` entry in the `ai_triage_ref` task |
| AI task fails: integration/model not found or not permitted | The integration name or model differs on your cluster, or the application isn't allowed to use it. See *Adapting the kit* |
| Validate Policy fails in Camunda or Orkes | No outbound internet to `orkes-api-tester.orkesconductor.com` |
| `process 'auto_claim' not found in Camunda` / parity check fails on every claim | The BPMN isn't deployed (Camunda was restarted). Redo setup step 2 |
| Review task not in Task Inbox | The task is unassigned. Assign it (see above), claim it as an admin, or complete it from the execution view |
| Cockpit shows no instances | Cockpit CE only shows running instances. Look at one while it waits at Adjuster Review |

---

## Appendix: Camunda 7 basics

| What | Where |
|---|---|
| Web apps (Cockpit, Tasklist, Admin) | http://localhost:8081/camunda/app/welcome/default/ (demo / demo) |
| REST API | http://localhost:8081/engine-rest |

```bash
docker compose up -d        # start (first run builds the image)
```

```bash
docker compose down         # stop and wipe data
```

```bash
docker logs -f camunda7     # logs
```

The container also ships Camunda's *Invoice Receipt* example. Official getting-started guide: https://docs.camunda.org/get-started/quick-start/

### Appendix: `camunda/OSS_Workflow.bpmn` (Conductor → Camunda)
A hand translation of a Conductor workflow (`OSS_Workflow`) into BPMN, the reverse direction:

| Conductor | BPMN |
|---|---|
| HTTP | Groovy script task (the HTTP connector isn't in Camunda Run); response saved as `<ref>_response` |
| SWITCH (randomInt > 1000) | exclusive gateway, condition via Spin JSON |
| DO_WHILE (5 iterations) | sequential multi-instance, cardinality 5 |
| FORK_JOIN / JOIN | parallel gateways |
| `userId` input | start-form field |

Not translated: `failureWorkflow` and `outputParameters`. Known issue: `http_ref_4` keeps a host typo from the Conductor source (`orkescouctor.com`), so it fails with UnknownHost.
