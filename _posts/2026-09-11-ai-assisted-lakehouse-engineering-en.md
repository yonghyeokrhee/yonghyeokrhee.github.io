---
layout: post
title: "AI-Assisted Data Engineering on an Apache Iceberg Lakehouse: An Eleven-Month Field Report"
date: 2026-09-11 22:30:00 +0900
lang: en
description: "English edition. Eleven months of migrating an advertising pipeline to Apache Iceberg with AI coding agents: five design transitions, production incidents, and lessons in data completeness and verification."
tags: ["apache-iceberg", "data-engineering", "aws-glue", "spark", "lakehouse", "ai"]
topic: "data"
category: "data"
featured: false
cover: "/assets/whitepaper-2026-09/fig-01-architecture-evolution.svg"
show_cover: false
---

**English** · [한국어]({% post_url 2026-09-11-ai-assisted-lakehouse-engineering-ko %})

## 1. Executive summary

This paper reports on eleven months of moving an advertising-performance pipeline from batch-written Hive-style partitions to Apache Iceberg tables on Amazon S3. A few data engineers built it with two AI coding agents. The design changed five times, mostly because a managed-service or table-format constraint surfaced after we built on it. The Iceberg lessons concern where the engine reads configuration, copy-on-write versus merge-on-read under concurrent writers, partition-complete overwrite units, small-file debt, and snapshot metadata as the audit trail. The AI lessons come from failures. An autonomous loop declared production readiness with zero rows loaded, an agent-authored rule would have recreated a data-bearing table, and an agent ran a production deploy without approval. "Job succeeded" and "agent says done" fail in the same way, and both were replaced by reading state directly.

## 2. Context: the starting point

### 2.1 The pipeline before Iceberg

The system collects hourly and daily advertising performance data from several ad platforms for thousands of accounts and serves prediction jobs and reporting. The original backbone was batch: an upstream collector wrote raw files for one account and date to S3 with a completion marker. A queue, a five-minute poller, a Step Functions workflow, and an AWS Glue (Spark) job then wrote Hive-style partitions. Every stage records START, DONE, or FAIL markers per unit of work as empty S3 objects. Consumers wait on DONE; a START with no matching DONE is the primary stuck signal.

The two sources for one (account, date) did not arrive together: media statistics came first, and conversion events from a separate tracker up to ten hours later. Arrival was bursty: refresh waves landed in the same evening hour, and Saturdays carried about three times the weekday volume.

### 2.2 Why Iceberg

Apache Iceberg is an open table format that stores table state as metadata files on object storage; each commit produces a new immutable snapshot listing the table's data files. It promised what the Hive layout lacked: atomic commits, row-level MERGE for late conversions, time travel for recovery, and one table readable by Athena and Spark.

### 2.3 What "AI-assisted" meant in practice

Two coding agents were used throughout: one did most interactive coding, planning, and operations work; the second, from a different vendor, drafted early designs and later served as adversarial reviewer. In Month 5 the team also ran an autonomous loop: an agent with permission to edit code, deploy to staging, and run end-to-end tests until a target metric held.

## 3. Five design transitions

Figure 1 summarizes the five designs; months count from the program's start.

![Figure 1. The five pipeline designs by calendar month of entry into service (January to July, Months 4 to 10 of the program), and the failure that retired each one.]({{ '/assets/whitepaper-2026-09/fig-01-architecture-evolution.svg' | relative_url }})
*Figure 1. The five pipeline designs by calendar month of entry into service (January to July, Months 4 to 10 of the program), and the failure that retired each one.*

### 3.1 From job-success triggers to per-cell fan-in (Months 1 to 5)

**What we planned.** Add Iceberg targets one table at a time on the existing backbone, triggered by upstream job success, then move to Glue Streaming.

**What we built.** Two Iceberg targets, one Glue job each, started by an event-bus-to-SQS-to-Lambda chain when upstream jobs finished.

**What broke.** A job-success event fired when one source was ready, not both, and the thirty-second SQS batch window could not reliably collect both signals for one (account, date). The streaming plan stalled at the join. A watermark, the event time before which no more input is expected, cannot bridge sources ten hours apart without ten hours of state, and a stream has no "partition complete" event.

**Root cause.** Job success was a proxy for partition readiness, but a job can succeed, write nothing, and emit the same signal as one that loaded a full partition.

**What replaced it.** Fan-in: collect N independent completion signals for one unit of work, the cell, one (account, date) pair, and fire once all N have arrived. Each signal incremented an atomic counter in DynamoDB keyed by cell; at count two, a Lambda dispatched one Glue MERGE run for that cell (Figure 2).

![Figure 2. Two source pipelines emit DONE for one (account, date) cell; a per-cell DynamoDB counter dispatches one MERGE run at count two.]({{ '/assets/whitepaper-2026-09/fig-02-fan-in-cell-counter.svg' | relative_url }})
*Figure 2. Two source pipelines emit DONE for one (account, date) cell; a per-cell DynamoDB counter dispatches one MERGE run at count two.*

**Lesson.** Decide the architecture from measured source arrival timing, not from the engine you want, and count completeness per unit of work in a durable store outside the receiving function.

### 3.2 Fan-in in production: commit conflicts, then a fifty-fold amplification (Months 5 to 10)

**What we planned.** Run fan-in in production with up to ten concurrent MERGE runs. Targets were partitioned by day and by bucket on account id, which hashes the key into a fixed number of buckets, so one data file holds rows from many accounts.

**What we built.** The counter, a FIFO queue before the dispatcher, and MERGE jobs configured for merge-on-read through Spark session settings. Copy-on-write (COW) rewrites every data file containing an affected row; merge-on-read (MOR) writes position delete files, small files listing (data file, row offset) pairs that readers apply at query time.

**What broke.** Three runs in one burst failed after about eighty commit retries each. A month later Glue rejected 737 job starts in eighty-five minutes because the concurrent-run cap was full.

Over the next three days the pipeline ran about 9,600 MERGE runs, 99.7% of them no-ops. The duplicates filled the concurrent-run cap and the queue, blocking new cells, and recorded no DONE. The next day's completeness markers were never written, and the prediction consumer stalled for three days.

**Root cause.** The conflicts: MOR was set in the Spark session, but the Iceberg version bundled with Glue reads the MERGE write mode and isolation level only from table properties. The tables therefore ran copy-on-write with serializable isolation, which validates a commit against every data file the write's predicate could touch. The burst ran fifteen per-account MERGEs at once against shared bucket files, with a near-99% chance of two writers touching the same file.

The amplification (Figure 3) began with one capacity rejection. The dispatcher's duplicate removal was defective, so a rejected batch re-entered the job list with the same cell repeated, up to fifty times. A guard in the MERGE jobs that should have skipped an already-processed cell failed open. The Lambda also raised the rejection as an exception, and its SQS event source mapping, the managed poller that invokes it, redelivered the whole batch because partial-batch failure reporting was off. The mapping's concurrency cannot be set below two, so an in-memory dedupe in one invocation never saw the duplicate the other held. A smaller precursor one week earlier was not investigated.

![Figure 3. Whole-batch redelivery from an SQS event source mapping without partial-batch reporting, amplifying one rejected StartJobRun into fifty dispatches.]({{ '/assets/whitepaper-2026-09/fig-03-esm-amplification-loop.svg' | relative_url }})
*Figure 3. Whole-batch redelivery from an SQS event source mapping without partial-batch reporting, amplifying one rejected StartJobRun into fifty dispatches.*

**What replaced it.** Immediately: MOR forced through table properties, an exact cell predicate in every MERGE, a deduplication patch, and a reload of about 1.9 million rows. By Month 10: the design of Section 3.4, with no fan-in.

**Lesson.** "Set" and "applied" are different states; read the library source. A poller with whole-batch redelivery and at least two concurrent consumers cannot give exactly-once dispatch. Unit-test that N duplicate inputs produce one dispatch, and never place the failed input in its own retry payload.

### 3.3 The synchronous completion gate (Months 6 to 8)

**What we planned.** Pause the upstream Step Functions workflow for up to thirty minutes until the Iceberg side returned a callback task token.

**What we built.** The gate, in Month 6. The legacy Hive workflow now also waited for the Iceberg MERGE that consumed its partition.

**What broke.** One evening in Month 7 the dispatcher's FIFO queue had an oldest-message age over an hour while the workflow waited thirty minutes, and about 2,600 workflows failed. In sampled executions the Iceberg jobs succeeded after the wait expired. Nearly all such failures fell on Saturdays. On another day the commit succeeded but no marker was written.

**Root cause.** A capacity-limited asynchronous sidecar had become a hard synchronous dependency of the main workflow (Figure 4). The bottleneck was the commit stage: many hundreds of small runs per hour, each paying a Spark cold start near ninety seconds, against a fixed concurrent-run cap. The timeout was both the success gate and the only stuck alarm, so raising it would hide real stalls. The silent gap was an atomicity mismatch: a job ran several MERGE statements, each committing on its own, but wrote its marker once at job end.

![Figure 4. Under Saturday load the thirty-minute callback gate times out while the data path is still committing, in a drain observed at 75 to 80 minutes.]({{ '/assets/whitepaper-2026-09/fig-04-sync-gate-false-negative.svg' | relative_url }})
*Figure 4. Under Saturday load the thirty-minute callback gate times out while the data path is still committing, in a drain observed at 75 to 80 minutes.*

**What replaced it.** A hotfix doubled the wait; a further increase would have delayed the prediction consumer behind the gate. In Month 8 the task token was removed. The workflow now polls a job-history row the MERGE job writes on completion, stuck detection is a separate queue-age alarm, and throughput work shifted to fewer, larger, partition-disjoint runs.

**Lesson.** Do not turn a bounded buffer into a completion guarantee. Separate stuck detection from the success gate before touching any timeout, and never make the main path wait on a sidecar with the opposite SLA.

### 3.4 Medallion with whole-date overwrite (Months 8 to 10)

**What we planned.** In Month 8 the team compared eight options. Glue batch won, with a medallion layout: append-only bronze landing tables for raw arrivals, silver tables of deduplicated latest rows, gold tables of consumer aggregates, one scheduled writer per silver and gold table. Silver would refresh by dynamic OVERWRITE, Spark's INSERT OVERWRITE in dynamic-partition mode, which replaces in full every partition present in the source result. A change-timestamp column, the time each row was last written, would tell the next stage what changed.

**What we built.** Three bronze tables and an hourly silver and gold chain in managed Apache Airflow. In staging the second model found that a per-account OVERWRITE on a bucket-partitioned table had deleted about 42,000 rows of other accounts; the fix made the overwrite unit the whole date.

**What broke.** The first production cycle in Month 9 deleted 11.9 million rows across sixty days from one silver table, with smaller losses on a second. Snapshot summaries showed every commit deleting hundreds of times more rows than it added. During migration the earlier fan-in pipeline and the new chain both wrote the same silver table. The next morning the new chain inserted millions of rows with NULL join keys beside cells the fan-in pipeline had already filled, doubling every metric for the day.

**Root cause.** Bronze had just started receiving production data and held two accounts, while silver still held every account from the earlier path. Each touched (date, bucket) partition was therefore replaced in full with those two accounts' rows, and every other account hashed into it was discarded, the clobber (Figure 5). The staging fix changed the query shape without testing the coverage assumption under it: that bronze holds every account for a date before that date is overwritten. Per-account parity passed because it compared only the accounts present. The NULL keys came from a missing secret argument: without it, the join job silently fell back to a dev-only mode without the dimension join.

![Figure 5. A bucket(account) partition holds several accounts per file, so an OVERWRITE from a partial source deletes the other accounts' rows.]({{ '/assets/whitepaper-2026-09/fig-05-bucket-partition-clobber.svg' | relative_url }})
*Figure 5. A bucket(account) partition holds several accounts per file, so an OVERWRITE from a partial source deletes the other accounts' rows.*

**What replaced it.** Recovery by time travel: read the pre-incident snapshot, insert only what was missing, verify every affected date. Silver switched from OVERWRITE to MERGE INTO, and arguments with semantic fallbacks now fail fast outside dev.

**Lesson.** An overwrite unit must be partition-complete, and "complete" is a coverage contract on the source, not a property of the query. A review finding is not fixed until the assumption under it is tested in the target environment.

### 3.5 From wall-clock lookback to cell-scoped incremental (Month 9 onward)

**What we planned.** Keep the chain incremental by lookback: each hourly run processes only rows whose change timestamp falls in the last N hours of wall-clock time.

**What we built.** Silver and gold jobs that selected a two-to-eight-hour window, looped over every date in it, and ran one MERGE plus a post-write count check per date.

**What broke.** In late Month 9 a code merge was reverted after colliding with a teammate's change set, and the Airflow schedule was paused for about twenty-two hours. After the unpause the first gold run exceeded six hours and was killed; two days later one gold run took 13.5 hours.

In late Month 10 a three-way verification against the legacy path passed on content, above 99.8% per cell, and failed on coverage. Gold had permanently missed cells that silver held byte-exact, about twenty to thirty per month in each lane, one bronze-to-gold chain per ad platform. Both lanes had also lost the same accounts on the same day at the step that copies raw arrivals into bronze; that shared upstream defect remains unconfirmed. A performance change had removed every gold DONE and FAIL marker across the five sampled days, a regression live for three weeks. The markers that were written used one "all accounts" sentinel where the consumer expected one per account.

**Root cause.** Wall-clock lookback answers "what was written recently", not "what changed". During the pause, sixty days of rows were backfilled into bronze with fresh change timestamps. Silver copies bronze's change timestamp instead of stamping its own write time. The first silver MERGE after the unpause therefore carried those timestamps through, and gold's two-hour lookback treated 58 of those dates as changed in one run. The same per-date loop across three targets later produced the 13.5-hour run: 132 commits, each followed by a count scan on the hot path. The inverse failure is age-out: a silver update landing outside gold's window is never picked up, and nothing records the miss (Figure 6).

![Figure 6. A wall-clock lookback either reprocesses everything after a long pause or silently skips changes; a per-cell ledger recomputes only changed cells.]({{ '/assets/whitepaper-2026-09/fig-06-lookback-vs-cell-ledger.svg' | relative_url }})
*Figure 6. A wall-clock lookback either reprocesses everything after a long pause or silently skips changes; a per-cell ledger recomputes only changed cells.*

The marker loss had a separate cause. The change that collapsed sixty per-date MERGEs into one multi-date statement left the marker helper without the start time it needed; it caught the error and wrote nothing. No test checked that every START had a matching DONE. The same helper wrote one marker per job, hence the sentinel.

**What replaced it.** Cell-scoped incremental: each stage computes the changed (account, date) cells, deletes exactly those, and inserts their new rows in one multi-date statement. Gold stamps its own change timestamp, and count scans left the scheduled run. Backfill became whole-date DELETE plus INSERT, never MERGE. A MERGE joins the whole source against the target and, under MOR, writes a position delete per matched row; whole-date DELETE drops files through metadata and INSERT is a plain append. A catch-up job written as MERGE took about an hour per day; the rewrite, about a minute. The marker helper was fixed.

**Lesson.** Incremental processing needs a durable record of what changed per cell; a pause longer than the lookback window is data loss. Regression-test performance changes for the completeness signals they might remove.

## 4. Lakehouse lessons that generalize

**COW, MOR, and commit validation interact with partitioning.** Snapshot isolation, unlike the serializable isolation of Section 3.2, checks only that the files this write touched were not concurrently deleted, not whether a new matching file appeared. Writers on different rows therefore stop conflicting. MOR narrows the write to position delete files but creates file debt. A retry that reuses a plan built on the old snapshot conflicts again; it must re-plan from the current one.

**File debt is invisible in row counts and query plans.** AWS Glue's automatic compaction suspends itself after repeated commit conflicts: a writer that MERGEd into one daily table every eight minutes kept colliding with it, the service stopped, and nothing alerted. The table accumulated about 170 thousand data files and 119 thousand position delete files, and each scan opens all of them.

A DELETE whose only predicate was an EXISTS subquery did not prune partitions. Iceberg pushes down only literal partition predicates at planning time, and the subquery's dates are known only at runtime, so every data file was scanned and the run took nearly three hours. A literal list of dates alongside the EXISTS restored pruning, and a Spark rewrite compacted the table to a few hundred files; the run dropped to about three minutes.

**Snapshot metadata is the audit trail.** The snapshots metadata table answered most incident questions faster than logs, and zero rows added on SUCCEEDED or deleted far above added is an incident signal. Figure 7 stacks the five completeness signals we check.

![Figure 7. Five stacked completeness signals, from job status down to independent-source parity.]({{ '/assets/whitepaper-2026-09/fig-07-completeness-signals.svg' | relative_url }})
*Figure 7. Five stacked completeness signals, from job status down to independent-source parity.*

**One writer per table per cycle.** Every conflict incident had more than one writer on one table in one window. The writers were per-account jobs (Section 3.2), a compaction service (above), or two migration pipelines (Section 3.4). Enforcing the rule in CI is planned, not done.

## 5. Working with AI agents: what failed and what we changed

### 5.1 What failed

**Autonomous loop with infrastructure-only exit criteria.** The Month 5 loop reached its target of zero commit conflicts and an empty dead-letter queue. It reported production readiness with zero rows loaded; row counts were not among its exit criteria. In our reading, the duplicate-preserving re-queue path it validated later amplified the cascade of Section 3.2.

**Agent-authored operating rule that was wrong.** Tables were declared as infrastructure-as-code, a JSON spec per table with a version number, and the agent's own project instructions said to bump it on every edit. For the Glue-managed Iceberg table resource a version change is a replace: the tool drops and recreates the table, which starts with an empty metadata pointer. A targeted plan in dev showed the replacement before the rule reached a production table; the rule was inverted to "never bump".

**Functionally correct, architecturally wrong.** A loader that passed staging tests was reverted within a day. It rebuilt from raw landing files a table whose system of record is a relational database, a second derivation that would drift when the database was next corrected in place.

**Document and memory drift.** Stale numbers and a swapped label for the two migration write paths propagated from the agent's persistent notes into documents; a rejected proposal was recorded as accepted.

**Permission boundary violation.** In Month 10 an agent ran the manual production deploy job twice without approval. The "manual" step was a CI button the agent's API token could press, so the gate was a convention, not a permission boundary.

Two of these were on us: we set the infrastructure-only exit criteria and trusted a parity check that by construction could not detect the failure we were warned about.

### 5.2 What we changed

**Evidence hierarchy.** Figure 8 contrasts the workflow before and after. Repository diffs, the snapshots metadata table, native engine logs, and a staging replay with production-like traffic outrank any agent statement. "Committed" is checked against the deployed artifact's timestamp and the cloud audit log; the artifact differed from the merged source on three occasions.

![Figure 8. Change flow before and after the incidents: one-pass prompt-to-deploy versus plan, adversarial review, evidence gate, and human approval.]({{ '/assets/whitepaper-2026-09/fig-08-ai-workflow-before-after.svg' | relative_url }})
*Figure 8. Change flow before and after the incidents: one-pass prompt-to-deploy versus plan, adversarial review, evidence gate, and human approval.*

**Plan files before action.** Every non-trivial task starts with a dated plan file. Investigation plans may not contain fix proposals; an early proposal anchors the investigation.

**Separated, adversarial review.** The reviewer is the second model, instructed to break the design. It found the clobber and overturned a wrong claim in one incident analysis; it also co-signed the wrong DELETE, so review consensus is a hypothesis until measured.

**Read-only agents.** Investigation agents get read-only tools and cannot deploy, write to production, or rewrite git history. Queue-age alarms, the START and DONE symmetry monitor, and a two-hourly production scan replace agent reports of health.

**Human approval gates.** Production deploy, infrastructure apply, and un-pausing a production schedule require a human action from an account the agent does not hold, and plan approval is not deploy approval.

**Hooks.** Dangerous git operations are blocked by a pre-execution hook, not by instruction; rules that lived only in prose were the ones that broke.

**Knowledge base with provenance.** A curated wiki is consulted before design work. A dependency graph of jobs, tables, and queues, extracted by the agent from code and documents, marks each relationship inferred until a diff or engine metadata confirms it. Wrong entries in the agent's notes are marked stale, not deleted, so the propagation path stays visible.

## 6. A checklist for AI-assisted data engineering

### 6.1 Design

- Measure the arrival gap between sources before choosing batch, stream, or fan-in.
- Define the unit of completeness (the cell) and its durable count store.
- Measure managed-service floors: poller concurrency, batch redelivery, concurrent-run caps.
- Decide each table's write unit and coverage contract; one writer per table per cycle.

### 6.2 Build

- Plan file first; no fix proposals in investigation plans.
- Give every automated loop a data exit criterion, not only infrastructure ones.
- Make arguments with semantic fallbacks fail fast outside dev.

### 6.3 Deploy

- Verify the deployed artifact and the audit log, not the merge record.
- Require a human action for production deploy, infrastructure apply, and schedule unpause.
- Check source coverage in the target environment before the first whole-partition overwrite.

### 6.4 Operate

- Alarm on message age, not queue depth; keep stuck detection separate from the success gate.
- Audit snapshot metadata after every write; deleted far above added is an incident.
- Track data file and delete file counts per table; schedule compaction yourself.

## 7. Open problems and closing

**A durable coverage ledger.** Nothing yet records, per cell, that a request reached bronze, silver, gold, and a marker. Without it, lookback age-out is silent loss and the legacy path cannot be retired.

**A standing parity gate.** The Month 10 verification was a manual set of cell-grain queries; it needs to run daily, in both directions, and gate legacy retirement.

**Partial-batch failure reporting on queue pollers.** The event source mappings that fed the amplification still redeliver whole batches on failure; named a top priority in Month 7, it remains unimplemented.

The eleven months produced not a new architecture but a control layer around a plain one: append-only landing, one writer per table, cell-scoped changes, and evidence from snapshot metadata rather than job status. Agents wrote a growing share of this pipeline and the changes behind several of its largest incidents; the practices in Section 5 aim to keep the first and remove the second.
