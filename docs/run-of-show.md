# Run-of-show: "Don't Get Stuck on Legacy BPM" — Camunda → Orkes demo

**When:** Thu Dec 17, 2026 · 9:00 PT / 12:00 ET · **Driver:** Sam · **Length:** ~18 min (target 15–20)
**Story:** Start with what Conductor is. Then take a claims process that lives in Camunda 7 and move it over in three steps: import the structure, port the logic and prove it matches, then modernize with real integrations, AI triage, and a human adjuster who sees the AI's reasoning.
**Balance:** Conductor and Orkes get ~90% of the time. Camunda appears for about a minute, as the "before" picture.

## Pre-flight (T-30 min)
- [ ] **Camunda running in the background.** It isn't shown live, but the parity check uses it. Run `docker compose up -d`, then `curl -s localhost:8081/engine-rest/process-definition/key/auto_claim | jq .version` should print a version number. If you get 404, redeploy:
      `curl -F deployment-name=auto_claim -F data=@camunda/auto_claim.bpmn http://localhost:8081/engine-rest/deployment/create`
- [ ] **"Before" picture:** Camunda Modeler open on `camunda/auto_claim.bpmn`, with **Validate Policy** selected and its script visible in the properties panel. (No Modeler? Open `camunda/auto_claim.jpeg` instead.)
- [ ] Terminal in this folder with Orkes credentials set: `export ORKES_PROFILE=<your profile>`, or the `ORKES_*` variables (see README, setup step 3).
- [ ] **Teaser execution for the overview.** Load a preview copy of the finished workflow and run one clean claim through it, so the overview has a completed execution to show:
      `scripts/load_backup.sh modernized --name auto_claim_preview --version 1`
      `source scripts/_orkes_auth.sh && orkes_auth && curl -s -X POST "$ORKES_API/workflow/auto_claim_preview" -H "X-Authorization: $ORKES_TOKEN" -H 'Content-Type: application/json' -d "$(jq '.[0] | {claimId,policyNumber,claimAmount,incidentDescription,incidentDate}' camunda/seed/claims.json)"`
      Or run it from the UI: Workflows → `auto_claim_preview` → **Run workflow**, and paste this input (CLM-1001, the clean claim):

      ```json
      {
        "claimId": "CLM-1001",
        "policyNumber": "POL-55821",
        "claimAmount": 1850,
        "incidentDescription": "Rear-ended at a stop light, minor bumper damage. Other driver admitted fault and a police report was filed.",
        "incidentDate": "2026-12-08"
      }
      ```

      Leave that execution open in a tab, on the diagram view.
- [ ] Orkes UI tabs, in this order: **(1)** the teaser execution, **(2)** Definitions → Workflows, **(3)** Executions, **(4)** Task Inbox.
- [ ] **Reset:** no `auto_claim` workflow on the cluster, so the import really is fresh. This doesn't touch `auto_claim_preview`:
      `source scripts/_orkes_auth.sh && orkes_auth && for v in 1 2 3; do curl -s -X DELETE -H "X-Authorization: $ORKES_TOKEN" "$ORKES_API/metadata/workflow/auto_claim/$v"; done`
- [ ] The `claim_triage` prompt and both forms (`claim_review_basic`, `claim_adjuster_review`) exist. The teaser step above loads them.
- [ ] Optional rehearsal: `scripts/load_backup.sh mirror --name dev_auto_claim_mirror --version 1`, then `scripts/parity_check.sh --workflow dev_auto_claim_mirror` should end in ✅ PARITY.
- [ ] The HUMAN task has **no assignee**. Set your own user or group in the task's assignment, or check that an unassigned task shows in your Task Inbox for claiming.
- [ ] Inputs to paste are in the talk track at the point you use them: §6 has the CLM-1003 run, the adjuster comment, and an optional CLM-1001 contrast run.

## Beats

| Time | Beat | What you do | Key line |
|---|---|---|---|
| 0:00–3:30 | **Conductor in brief** | Teaser execution tab: the green path, then click one task to show its input/output. Open the workflow editor's add-task menu to show the task types. Mention versions in the definition. | "A workflow is a definition, tasks do the work, and every execution is durable and fully visible. Here's where we'll end up in 15 minutes." |
| 3:30–4:30 | **The starting point** | Modeler: one sweep of the diagram, then the script in Validate Policy. Don't run anything in Camunda. | "A solid process with real business decisions in it. We want to keep all of that, and take it further." |
| 4:30–6:30 | **Import: structure first** (v1) | Orkes → Definitions → Workflow → dropdown next to *Define workflow* → **Import BPMN** → `camunda/auto_claim.bpmn` → Save. Point at FORK/JOIN, the SWITCHes, HUMAN. Open one INLINE placeholder. | "The structure came over in one click. The scripts and conditions didn't. That's the logic, and we rebuild it deliberately." |
| 6:30–9:00 | **Logic next** (v2) | `scripts/load_backup.sh mirror` → open **v2**: Fraud Check (now JS) and Auto-approve (the old condition is in the description). Run `scripts/parity_check.sh --version 2` → **✅ PARITY**. | "Same claims through both engines, same results. *That's* when you switch over. Not before." |
| 9:00–13:00 | **Modernize** (v3) | 1. Retry settings on **Validate Policy**. 2. Add an **LLM Chat Complete** task after the join with the `claim_triage` prompt. 3. Change the **Adjuster Review** form to `claim_adjuster_review`. Save as **v3**. If an edit goes wrong: `scripts/load_backup.sh modernized`. | "On Orkes, improvements are small, versioned changes. The AI reads the claim; the human still decides." |
| 13:00–16:30 | **Run it** | Run v3 with **CLM-1003** (input in §6). Executions → the AI task output (HIGH risk, the signals). Task Inbox → open the form → **deny**. Back in the execution: Send Denial → end. | "AI does the reading, the adjuster makes the call, and every step is on the record." |
| 16:30–18:00 | **Close** | `scripts/import_bpmn.sh --from-camunda auto_claim --name auto_claim_ci`, then the recap. | "Import the structure, rebuild the logic, prove it matches, switch over, then modernize at your own pace." |

**Running long? Cuts that bring it to ~15 min:**
1. **Modernize:** load v3 with `scripts/load_backup.sh modernized` and walk through the three changes instead of making them live. Saves ~2 min.
2. **Close:** skip the CLI import and just say it. Saves ~45 s.
3. **Logic next:** skip the live parity run and show the ✅ result from your rehearsal. Saves ~30 s.

## Talk track

### 1. Conductor in brief (0:00–3:30)
**[Tab 1: teaser execution]**
> "Before we look at the process we're migrating, a quick picture of where it's going.
>
> Conductor is an open-source workflow orchestration engine. It was built at Netflix to coordinate their microservices, and Orkes is the company founded by its creators. We run it as an enterprise platform, in our cloud or yours.
>
> Three ideas carry you through everything you'll see today."

> "**One: workflows are definitions.** JSON under the hood, which you can build visually like this, write in code with our SDKs, or, as you'll see, import from BPMN. Every definition is versioned, and different versions run side by side."

**[Click a task in the execution → input/output]**
> "**Two: tasks do the work.** Some are built in: HTTP calls, inline JavaScript, decisions, parallel branches, waits, human approvals, and LLM calls."

**[Workflow editor → add-task menu]**
> "Others are workers: your own code, in any language, picking up work from Conductor."

**[Back to the execution]**
> "**Three: every execution is durable and visible.** State is saved at every step. If a service is down, the task retries; if something fails, you retry or restart from where it stopped. And you get this view of every run: the path it took, and exactly what went in and out of each step.
>
> This is a claims workflow we'll build in the next fifteen minutes, starting from an existing BPMN process."

### 2. The starting point (3:30–4:30)
**[Camunda Modeler]**
> "Here's where we start: an auto insurance claim process, modeled in standard BPMN. Validate the policy, run a fraud check and a damage estimate in parallel, auto-approve small clean claims, and send the rest to an adjuster.
>
> It's a solid process, and it's running today. If you've worked in BPMN, it'll look familiar. That's the point: this diagram captures decisions your team has already made, and you shouldn't have to throw them away to move."

**[Validate Policy → script]**
> "The logic lives in script tasks like this one: the policy lookup, the fraud rules. Keep an eye on these, because they're the part we'll carry over deliberately.
>
> Now say the business wants AI to help triage claims, and wants to run this at a much bigger scale. Let's bring it into Conductor without starting from scratch."

### 3. Import: structure first (4:30–6:30)
**[Orkes → Import BPMN]**
> "Same BPMN file, straight out of Camunda. Import… and there it is. Version one of a Conductor workflow."

**[Point at the diagram]**
> "The structure came across intact: the parallel checks, both decision points, the human review, both endings."

**[Open an INLINE task]**
> "What *didn't* come across is the Groovy and the conditions. That's deliberate: it's your business logic, and you want to rebuild it on purpose, not copy it blindly."

### 4. Logic next (6:30–9:00)
**[Terminal → `scripts/load_backup.sh mirror` → open v2]**
> "Version two is the same diagram and the same task names, with the logic filled in. The fraud rules are now plain JavaScript."

**[Terminal → `scripts/parity_check.sh --version 2`]**
> "Now the important part. This sends the same three claims through *both* engines, Camunda and Orkes, and compares which steps ran and what came out: fraud scores, estimates, payouts."

**[✅ PARITY]**
> "Identical. That's the moment you switch traffic over: when the behavior matches, not when the diagram looks right."

### 5. Modernize (9:00–13:00)
> "We're on Orkes now, so improving the process is a small, versioned change."

**[Validate Policy → retries]**
> "The policy lookup is a real HTTP task, with retries and timeouts as settings, not code."

**[Add LLM Chat Complete after the join → `claim_triage`]**
> "Next, an AI step that reads the claim like an adjuster would. It summarizes what happened, rates severity and fraud risk, lists the specific red flags, and recommends a next step. The prompt is a managed template, versioned like everything else."

**[Adjuster Review → form `claim_adjuster_review` → Save as v3]**
> "And the key point: the human still decides. We just put the AI's reasoning in front of them. Save, and that's version three. Versions one, two and three all still exist."

### 6. Run it (13:00–16:30)
**[Workflows → `auto_claim` → Run workflow → pick version 3 → paste input]**

```json
{
  "claimId": "CLM-1003",
  "policyNumber": "POL-90044",
  "claimAmount": 23900,
  "incidentDescription": "Car was stolen overnight and found burned two days later. No witnesses. Policy was upgraded to full coverage last week. Would prefer a cash settlement.",
  "incidentDate": "2026-12-11"
}
```

> "A suspicious one: car stolen overnight, found burned, no witnesses, and the customer would prefer cash."

**[Executions → AI task output]**
> "The AI rates it high risk and lists the signals it found…" *(read them from the screen)* "…and suggests a denial. But it doesn't get to make that call."

**[Task Inbox → form → leave *Approve claim* unticked → paste the comment → Complete]**

```text
Denied: theft combined with fire, no witnesses, coverage upgraded the week before the loss, and a request for cash settlement. Referred to the special investigations unit.
```

> "The adjuster sees the summary, the signals and the reasoning, and decides in seconds."

**[Back to the execution]**
> "And here's the full record: every step, every input and output, how long each one took. Auditable, retryable, versioned."

**Optional contrast run (+45 s, only if you're ahead of time).** Run v3 again with the clean claim. It goes straight through to payout with no human step.

```json
{
  "claimId": "CLM-1001",
  "policyNumber": "POL-55821",
  "claimAmount": 1850,
  "incidentDescription": "Rear-ended at a stop light, minor bumper damage. Other driver admitted fault and a police report was filed.",
  "incidentDate": "2026-12-08"
}
```

> "Same workflow, a clean claim: the AI rates it low risk, it's auto-approved and paid in seconds, and nobody had to touch it."

### 7. Close (16:30–18:00)
**[Terminal → `scripts/import_bpmn.sh --from-camunda auto_claim --name auto_claim_ci`]**
> "One last thing. Everything I did in the UI also works from the command line. This pulls the process straight out of Camunda's API and imports it, so when you have fifty processes instead of one, it goes into a pipeline."

> "So: import the structure, rebuild the logic, prove it matches, switch over, then modernize at your own pace. Back to you, Mangat."

## Switch-over path: structure first, logic next

| Version | How it's made | What it proves | Parity vs Camunda |
|---|---|---|---|
| **v1** structure | Import BPMN (UI or `import_bpmn.sh`) | The model comes across with no rewrite | ❌ Every claim goes to review and gets **denied**, even ones the adjuster approves (conditions aren't translated) |
| **v2** logic | `orkes/auto_claim_mirror.json`: same structure and ref names, Groovy → JS, JUEL → graaljs SWITCH, Camunda form → `claim_review_basic`, Groovy HTTP call → HTTP task | The port behaves identically, so it's safe to switch traffic | ✅ 3/3 claims: same path, fraudScore, damageEstimate, claimStatus, payoutAmount, payoutReference (tested Dec 15) |
| **v3** modernize | `orkes/auto_claim_modernized.json` | Improvements you couldn't easily make in Camunda | Intentionally different (AI changes routing) |

Changes from v1 to v2 (the "logic next" checklist a real migration follows):
1. Workflow inputs + `inputTemplate` defaults from the Camunda start form.
2. Each Groovy script task → INLINE JS with the same variables. Validate Policy's HTTP call → native HTTP task.
3. Each JUEL condition → `graaljs` SWITCH expression. The original condition is kept in the task `description`.
4. JOIN `joinOn` filled in.
5. `Adjuster Review_ref` → `adjuster_review_ref` (the importer's ref name had a space), plus a form mirroring the Camunda one.
6. Workflow output = the Camunda process variables people care about.

Not carried over: the Camunda assignee `demo` (the HUMAN task is unassigned), and `policyValid`/`policyStatus`, which nothing in the Camunda process reads.

## What the importer does (tested Dec 14, 2026, Orkes v5.5.11)

| BPMN element | Result in Orkes | Note |
|---|---|---|
| Parallel gateway fork/join | `FORK_JOIN` + `JOIN` | ✅ |
| Exclusive gateways (nested) + merge | nested `SWITCH`, shared tail after the switch | ✅ Semantics preserved: the denial branch ends in TERMINATE |
| End events | `TERMINATE` (COMPLETED) | ✅ |
| User task | `HUMAN` | Form fields + assignee dropped; ref name built from the *name* (`Adjuster Review_ref`, with a space) |
| Groovy script tasks | `INLINE` placeholder (`$.value1 + $.value2`) | Script not carried, so re-implement it (we did: JS or HTTP) |
| Gateway conditions | `switchCaseValue: ""`, default branch always taken | Both switches got the case key `${approved}`, even the auto-approve one (looks like an importer bug; worth raising with eng before the webinar) |
| Start-event form fields | not mapped to workflow inputs | Add `inputParameters` by hand |
| `overwrite=false` on an existing name | HTTP 200 with `[]` | The docs say 500; the script handles the empty result |

**Practical tip:** the imported v1 *runs*, but because of the empty conditions every claim goes to the HUMAN task. If you show a v1 run, say so up front ("structure first, logic next").

## Expected results (dry-run Dec 14)
- **CLM-1001** ($1,850 rear-ended): AI LOW/APPROVE → auto-approve → HTTP payout → PAID $1,702. ~5 s.
- **CLM-1002** ($14,200 truck, red light): AI MEDIUM/LOW-risk/APPROVE → adjuster → approve → PAID $13,064.
- **CLM-1003** ($23,900 stolen + burned): AI HIGH/HIGH/DENY_SUGGESTED, signals: theft + fire, no witnesses, recent policy upgrade, cash → adjuster → deny → DENIED.

LLM wording varies between runs; the risk levels were stable in testing.

## Recovery
| Problem | Fix |
|---|---|
| Live edit goes sideways | `scripts/load_backup.sh modernized` loads `auto_claim` v3 complete; `mirror` loads v2 |
| Parity check fails live | Usually Camunda is down or the BPMN isn't deployed. Show the rehearsal result in this doc instead |
| UI import fails | `scripts/import_bpmn.sh camunda/auto_claim.bpmn` |
| LLM task fails with "must contain the word 'json'" | The task needs the `messages` user line that mentions json (already in the backup JSON) |
| Human task not in inbox | Complete it from the execution view, or `curl -X POST "$ORKES_API/tasks/<workflowId>/adjuster_review_ref/COMPLETED" -H "X-Authorization: $ORKES_TOKEN" -H 'Content-Type: application/json' -d '{"approved":false,"adjusterComment":"Fraud indicators"}'` |
| Camunda container down | `docker compose up -d`; redeploy the BPMN (H2 data is wiped on `down`) |
