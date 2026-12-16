# Run-of-show: "Don't Get Stuck on Legacy BPM" — Camunda → Orkes demo

**When:** Thu Dec 17, 2026 · 9:00 PT / 12:00 ET · **Driver:** Sam · **Length:** ~13 min
**Story:** A carrier's auto-claim (FNOL) process lives in Camunda 7. We move it to Orkes in one import, run it, then do what was painful before: real integrations with retries, AI triage, and a human adjuster who sees the AI's reasoning.

## Pre-flight (T-30 min)
- [ ] `docker compose up -d` and open Cockpit + Tasklist (http://localhost:8081/camunda/app/, demo/demo). Run `curl -s localhost:8081/engine-rest/process-definition/key/auto_claim | jq .version`; it should print a version number. If you get 404, redeploy:
      `curl -F deployment-name=auto_claim -F data=@camunda/auto_claim.bpmn http://localhost:8081/engine-rest/deployment/create`
- [ ] Camunda Modeler open on `camunda/auto_claim.bpmn`, with the **Validate Policy** script visible in the properties panel.
- [ ] Terminal in this folder with Orkes credentials set: `export ORKES_PROFILE=<your profile>`, or the `ORKES_*` variables (see README, setup step 3).
- [ ] Orkes UI logged in. Tabs: Definitions → Workflows, Executions, Task Inbox.
- [ ] **Reset:** no `auto_claim` workflow on the cluster, so the import really is fresh:
      `source scripts/_orkes_auth.sh && orkes_auth && for v in 1 2 3; do curl -s -X DELETE -H "X-Authorization: $ORKES_TOKEN" "$ORKES_API/metadata/workflow/auto_claim/$v"; done`
- [ ] The `claim_triage` prompt and both forms (`claim_review_basic`, `claim_adjuster_review`) exist. To refresh them without touching `auto_claim`, run `scripts/load_backup.sh mirror --name dev_auto_claim_mirror --version 1`.
- [ ] Optional rehearsal: `scripts/parity_check.sh --workflow dev_auto_claim_mirror` should end in ✅ PARITY.
- [ ] The HUMAN task currently has **no assignee**. Before the webinar, set your own user or group in the task's assignment, or check that an unassigned task shows in your Task Inbox for claiming.
- [ ] Terminal open in this folder with the seed inputs from `camunda/seed/claims.json` ready to paste.

## Beats

| Time | Beat | What you do | Talk track (key line) |
|---|---|---|---|
| 0:00–2:00 | **The legacy process** | Modeler: walk through the diagram, click Validate Policy to show the Groovy. Tasklist: start *Auto Claim (FNOL)* with CLM-1002, open the Adjuster Review form, approve. Cockpit: completed instance. | "It works, but the policy lookup, the fraud rules, everything is Groovy buried in the model. Changing a rule is a redeploy. Adding AI? Good luck." |
| 2:00–4:00 | **Import** | Orkes → Definitions → Workflow → dropdown next to *Define workflow* → **Import BPMN** → upload `camunda/auto_claim.bpmn` → Import. The diagram appears; save it. | "No rewrite, no consultants. Every process in the file becomes a versioned Conductor workflow." |
| 4:00–5:30 | **Structure first** (v1) | Point at FORK/JOIN, the nested SWITCHes, HUMAN, TERMINATE. Open an INLINE task and show the placeholder. | "Structure, branching, parallelism and the human step all came over. The Groovy and the conditions didn't. That's the logic, and that's the part we rebuild deliberately." |
| 5:30–7:30 | **Logic next** (v2) | Run `scripts/load_backup.sh mirror` → `auto_claim` **v2**. Open Fraud Check (the Groovy rules, now JS) and Auto-approve (the old JUEL condition sits in the task description). Then run `scripts/parity_check.sh --version 2` → **✅ PARITY**. | "Same claims through both engines: same path, same scores, same payouts. *That's* when you switch traffic over. Not before." |
| 7:30–10:30 | **Modernize** (v3), live edits on top of v2, keep them small | 1. Show the retry settings on **Validate Policy** (already HTTP in v2). 2. Add an **LLM Chat Complete** task after the join with the `claim_triage` prompt. 3. Change the **Adjuster Review** form to `claim_adjuster_review`. Save as **v3**. If any edit goes wrong: `scripts/load_backup.sh modernized`, then refresh. | "Now that we're on Orkes, improvements are small, versioned changes: an LLM that reads the claim like an adjuster would, and the human still decides." |
| 10:30–13:00 | **Run it** | Run v3 with **CLM-1003** (stolen + burned). Executions: the AI task output shows HIGH risk and 4 signals. Task Inbox: open the form, read the AI rationale, **deny**. Back in the execution: Send Denial → TERMINATE. | "AI does the reading; the adjuster decides. v1, v2 and v3 sit side by side. Roll forward or back per version." |
| close | **Bulk migration** | Run `scripts/import_bpmn.sh --from-camunda auto_claim --name auto_claim_ci` | "Same thing from the command line, pulled straight from Camunda's REST API: one command per process, ready for CI." |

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
