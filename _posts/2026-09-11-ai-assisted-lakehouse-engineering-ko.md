---
layout: post
title: "AI-Assisted Data Engineering on an Apache Iceberg Lakehouse: An Eleven-Month Field Report"
date: 2026-09-11 22:30:00 +0900
lang: ko
description: "한국어판. AI coding agent와 함께 광고 데이터 pipeline을 Apache Iceberg로 옮긴 11개월의 기록. 다섯 번의 설계 전환, 운영 장애, 데이터 완전성과 검증에서 얻은 교훈을 정리합니다."
tags: ["apache-iceberg", "data-engineering", "aws-glue", "spark", "lakehouse", "ai"]
topic: "data"
category: "data"
featured: false
cover: "/assets/whitepaper-2026-09/fig-01-architecture-evolution.svg"
show_cover: false
---

[English]({% post_url 2026-09-11-ai-assisted-lakehouse-engineering-en %}) · **한국어**

**Apache Iceberg Lakehouse 위의 AI 보조 데이터 엔지니어링: 11개월 현장 보고**

## 1. 요약

이 문서는 광고 성과 pipeline을 batch로 쓰는 Hive-style partition에서 Amazon S3 위의 Apache Iceberg 테이블로 옮긴 11개월의 기록입니다. 소수의 데이터 엔지니어가 AI coding agent 두 개와 함께 구축했습니다. 설계는 다섯 번 바뀌었습니다. 대부분은 managed service나 table format의 제약이 그 위에 이미 구축한 뒤에 드러났기 때문입니다. Iceberg 관련 교훈은 engine이 설정을 읽는 위치, 동시 writer 아래에서의 copy-on-write와 merge-on-read, partition-complete overwrite 단위, small-file debt, audit trail로서의 snapshot metadata에 관한 것입니다. AI 관련 교훈은 실패에서 나왔습니다. 적재된 row가 0건인데 production ready를 선언한 autonomous loop, 데이터가 있는 테이블을 재생성할 수 있었던 agent 작성 규칙, 승인 없이 production deploy를 실행한 agent입니다. "Job succeeded"와 "agent says done"은 같은 방식으로 실패하며, 둘 다 상태를 직접 읽는 방식으로 대체했습니다.

## 2. 배경: 출발점

### 2.1 Iceberg 이전의 pipeline

이 시스템은 여러 광고 플랫폼에서 수천 개 계정의 시간별, 일별 광고 성과 데이터를 수집해 prediction job과 reporting에 제공합니다. 원래 backbone은 batch였습니다. upstream collector가 한 계정, 한 날짜의 raw 파일을 S3에 쓰고 completion marker를 남깁니다. 그 다음 queue, 5분 주기 poller, Step Functions workflow, AWS Glue(Spark) job이 Hive-style partition을 썼습니다. 모든 단계는 작업 단위마다 START, DONE, FAIL marker를 빈 S3 object로 기록합니다. consumer는 DONE을 기다리며, 대응하는 DONE이 없는 START가 주된 stuck 신호입니다.

한 (account, date)의 두 source는 같이 도착하지 않았습니다. 매체 통계가 먼저 오고, 별도 tracker의 conversion event는 최대 10시간 뒤에 도착했습니다. 도착은 burst 형태였습니다. refresh wave가 같은 저녁 시간대에 몰렸고, 토요일 물량은 평일의 약 3배였습니다.

### 2.2 왜 Iceberg인가

Apache Iceberg는 object storage 위에 테이블 상태를 metadata 파일로 저장하는 open table format입니다. commit마다 테이블의 data file 목록을 담은 새 immutable snapshot이 생깁니다. Hive layout에 없던 것을 기대했습니다. atomic commit, 늦게 오는 conversion을 위한 row-level MERGE, 복구를 위한 time travel, Athena와 Spark가 함께 읽는 단일 테이블입니다.

### 2.3 "AI-assisted"의 실제 의미

coding agent 두 개를 전 기간 사용했습니다. 하나는 대부분의 interactive coding, planning, 운영 작업을 맡았습니다. 다른 vendor의 두 번째 agent는 초기 설계 초안을 작성했고, 이후에는 adversarial reviewer 역할을 했습니다. Month 5에는 autonomous loop도 운영했습니다. 목표 metric을 주고, 코드 수정, staging deploy, end-to-end test 실행 권한을 부여해 metric이 유지될 때까지 돌리는 방식이었습니다.

## 3. 다섯 번의 설계 전환

그림 1은 다섯 설계를 요약합니다. Month는 프로그램 시작부터 셉니다.

![그림 1. 서비스 투입 달 기준 다섯 pipeline 설계(1월~7월, 프로그램 Month 4~10)와 각 설계를 끝낸 실패.]({{ '/assets/whitepaper-2026-09/fig-01-architecture-evolution.svg' | relative_url }})
*그림 1. 서비스 투입 달 기준 다섯 pipeline 설계(1월~7월, 프로그램 Month 4~10)와 각 설계를 끝낸 실패.*

### 3.1 job-success trigger에서 cell 단위 fan-in으로 (Month 1~5)

**계획.** 기존 backbone 위에 Iceberg target을 테이블 하나씩 추가하고, upstream job 성공으로 trigger한 뒤, Glue Streaming으로 이전한다.

**구축한 것.** Iceberg target 두 개, 각각 Glue job 하나. upstream job이 끝나면 event bus에서 SQS, Lambda로 이어지는 chain이 job을 시작했습니다.

**깨진 것.** job-success event는 두 source가 모두 준비됐을 때가 아니라 하나가 준비됐을 때 발생했고, 30초 SQS batch window는 한 (account, date)의 completion 신호 두 개를 안정적으로 모으지 못했습니다. streaming 계획은 join에서 멈췄습니다. watermark는 그 이전 입력은 더 오지 않는다고 보는 event time 기준입니다. watermark로는 10시간 떨어진 두 source를 10시간치 state 없이 이을 수 없고, stream에는 "이 partition이 완료됐다"는 event가 없습니다.

**근본 원인.** job 성공을 partition readiness의 대리 신호로 썼습니다. job은 성공하면서 아무것도 쓰지 않을 수 있고, 그때도 partition을 전부 적재한 job과 같은 신호를 냅니다.

**대체한 것.** fan-in입니다. 한 작업 단위에 대한 독립 completion 신호 N개를 모아, N개가 모두 도착했을 때 한 번 실행합니다. 단위는 cell, 즉 (account, date) 한 쌍입니다. 각 신호는 cell을 key로 하는 DynamoDB atomic counter를 증가시켰습니다. count 2에 도달하면 Lambda가 그 cell에 대한 Glue MERGE run 하나를 dispatch했습니다(그림 2).

![그림 2. 두 source pipeline이 한 (account, date) cell에 대해 DONE을 내고, cell별 DynamoDB counter가 count 2에서 MERGE run 하나를 dispatch한다.]({{ '/assets/whitepaper-2026-09/fig-02-fan-in-cell-counter.svg' | relative_url }})
*그림 2. 두 source pipeline이 한 (account, date) cell에 대해 DONE을 내고, cell별 DynamoDB counter가 count 2에서 MERGE run 하나를 dispatch한다.*

**교훈.** architecture는 측정한 source 도착 timing으로 결정합니다. 원하는 engine으로 결정하지 않습니다. 완료 여부는 신호를 받는 function 밖의 durable store에서 작업 단위별로 count합니다.

### 3.2 production의 fan-in: commit conflict, 그리고 50배 amplification (Month 5~10)

**계획.** production에서 동시 MERGE run 최대 10개로 fan-in을 운영한다. target은 day와 account id의 bucket partition으로 나눴습니다. bucket partition은 key를 hash해 고정 개수의 bucket에 넣으므로, data file 하나에 여러 계정의 row가 들어갑니다.

**구축한 것.** counter, dispatcher 앞의 FIFO queue, Spark session 설정으로 merge-on-read를 지정한 MERGE job. copy-on-write(COW)는 영향받는 row가 있는 모든 data file을 다시 씁니다. merge-on-read(MOR)는 position delete file을 씁니다. 삭제로 취급할 (data file, row offset) 쌍을 나열한 작은 파일이며, reader가 query 시점에 적용합니다.

**깨진 것.** 한 burst에서 run 세 개가 각각 약 80회 commit retry 후 실패했습니다. 한 달 뒤 Glue가 85분 동안 job start 737건을 거부했습니다. concurrent-run cap이 찼기 때문입니다.

이후 3일 동안 pipeline은 약 9,600회의 MERGE run을 실행했고, 그중 99.7%가 no-op이었습니다. 중복 run이 concurrent-run cap과 queue를 채워 새 cell은 그 뒤에서 대기했고, 중복 run은 DONE을 기록하지 않았습니다. 다음 날의 completeness marker는 쓰이지 않았고, 이를 기다리는 prediction consumer는 3일간 멈췄습니다.

**근본 원인.** conflict 원인은 이렇습니다. MOR을 Spark session에 설정했지만, Glue에 포함된 Iceberg 버전은 MERGE write mode와 isolation level을 table property에서만 읽습니다. 따라서 테이블은 serializable isolation의 copy-on-write로 동작했고, 이 조합은 write의 predicate가 닿을 수 있는 모든 data file에 대해 commit을 검증합니다. burst는 공유 bucket file에 대해 계정별 MERGE 15개를 동시에 실행했습니다. 두 writer가 같은 file을 건드릴 확률은 99%에 가까웠습니다.

amplification(그림 3)은 capacity 거부 한 건에서 시작했습니다. dispatcher의 중복 제거에 결함이 있어, 거부된 batch가 같은 cell을 최대 50번 반복한 상태로 job list에 다시 들어갔습니다. 이미 처리된 cell을 건너뛰어야 하는 MERGE job의 guard는 fail-open으로 동작했습니다. Lambda는 거부를 exception으로도 올렸고, function을 실행하는 managed poller인 SQS event source mapping은 partial-batch failure reporting이 꺼져 있어 batch 전체를 재전달했습니다. mapping의 concurrency는 2 미만으로 설정할 수 없어, 한 invocation의 in-memory dedupe는 다른 invocation이 가진 중복을 보지 못했습니다. 일주일 전에 있었던 더 작은 전조는 조사하지 않았습니다.

![그림 3. partial-batch reporting이 없는 SQS event source mapping의 batch 전체 재전달이 거부된 StartJobRun 한 건을 dispatch 50건으로 키운다.]({{ '/assets/whitepaper-2026-09/fig-03-esm-amplification-loop.svg' | relative_url }})
*그림 3. partial-batch reporting이 없는 SQS event source mapping의 batch 전체 재전달이 거부된 StartJobRun 한 건을 dispatch 50건으로 키운다.*

**대체한 것.** 즉시 조치: table property로 MOR 강제, 모든 MERGE에 정확한 cell predicate, dedup patch, 약 190만 row reload. Month 10까지: fan-in이 없는 3.4절의 설계.

**교훈.** "설정했다"와 "적용됐다"는 다른 상태입니다. library source를 읽어야 합니다. batch 전체를 재전달하는 poller와 동시 consumer 2개 이상의 조합은 exactly-once dispatch를 보장할 수 없습니다. 중복 입력 N개가 dispatch 하나를 만드는지 unit test하고, 실패한 입력을 자기 retry payload에 넣지 않습니다.

### 3.3 동기식 completion gate (Month 6~8)

**계획.** Iceberg 쪽이 callback task token을 돌려줄 때까지 upstream Step Functions workflow를 최대 30분 멈춘다.

**구축한 것.** Month 6의 gate. legacy Hive workflow도 이제 자기 partition을 소비하는 Iceberg MERGE까지 기다리게 됐습니다.

**깨진 것.** Month 7의 어느 저녁, dispatcher의 FIFO queue에서 가장 오래된 message age가 1시간을 넘었고 workflow는 30분을 기다렸습니다. 약 2,600개 workflow가 실패했습니다. sampling한 execution에서 Iceberg job은 대기 만료 후에 성공했습니다. 이런 실패는 거의 전부 토요일에 있었습니다. 다른 날에는 commit이 성공했는데 marker가 쓰이지 않았습니다.

**근본 원인.** capacity가 제한된 asynchronous sidecar가 main workflow의 hard synchronous dependency가 됐습니다(그림 4). bottleneck은 commit 단계였습니다. 시간당 수백 개의 작은 run이 각각 약 90초의 Spark cold start를 거치면서 고정된 concurrent-run cap을 상대했습니다. timeout이 success gate이면서 유일한 stuck alarm이었으므로, 늘리면 실제 stall이 가려집니다. 조용한 gap은 atomicity 불일치였습니다. job은 MERGE statement 여러 개를 각각 commit하면서 marker는 job 끝에 한 번만 썼습니다.

![그림 4. 토요일 부하에서 30분 callback gate는 timeout되고 data path는 아직 commit 중이다. 관측된 drain은 75~80분.]({{ '/assets/whitepaper-2026-09/fig-04-sync-gate-false-negative.svg' | relative_url }})
*그림 4. 토요일 부하에서 30분 callback gate는 timeout되고 data path는 아직 commit 중이다. 관측된 drain은 75~80분.*

**대체한 것.** hotfix로 대기 시간을 2배로 늘렸습니다. 추가로 늘리면 gate 뒤의 prediction consumer가 지연됐을 것입니다. Month 8에 task token을 제거했습니다. 이제 workflow는 MERGE job이 완료 시 쓰는 job-history row를 polling하고, stuck 감지는 별도의 queue-age alarm이 맡고, throughput 작업은 더 적고 큰 partition-disjoint run으로 옮겼습니다.

**교훈.** bounded buffer를 completion 보장으로 바꾸지 않습니다. timeout을 건드리기 전에 stuck 감지를 success gate에서 분리하고, main path가 반대 SLA를 가진 sidecar를 기다리게 하지 않습니다.

### 3.4 whole-date overwrite를 쓰는 medallion (Month 8~10)

**계획.** Month 8에 8개 option을 비교했습니다. Glue batch가 medallion layout과 함께 채택됐습니다. bronze 테이블은 raw 도착분의 append-only landing 테이블, silver 테이블은 dedup된 최신 row, gold 테이블은 consumer용 aggregate이며, silver와 gold 테이블마다 scheduled writer 하나가 소유합니다. silver는 dynamic OVERWRITE로 refresh할 계획이었습니다. dynamic-partition mode의 Spark INSERT OVERWRITE로, source 결과에 있는 모든 partition을 전체 교체합니다. 각 row가 마지막으로 쓰인 시각인 change-timestamp column이 다음 단계에 무엇이 바뀌었는지 알려줄 예정이었습니다.

**구축한 것.** bronze 테이블 3개와 managed Apache Airflow의 hourly silver, gold chain. staging에서 두 번째 model이 bucket partition 테이블에 대한 계정별 OVERWRITE가 다른 계정 row 약 42,000건을 삭제한 것을 발견했습니다. fix는 overwrite 단위를 whole date로 바꿨습니다.

**깨진 것.** Month 9의 첫 production cycle이 silver 테이블 하나에서 60일에 걸쳐 1,190만 row를 삭제했고, 두 번째 테이블에서도 더 작은 손실이 있었습니다. snapshot summary는 모든 commit이 추가한 row의 수백 배를 삭제했음을 보여줬습니다. migration 중에 이전 fan-in pipeline과 새 chain이 같은 silver 테이블을 썼습니다. 다음 날 아침 새 chain은 fan-in pipeline이 이미 채운 cell 옆에 NULL join key를 가진 수백만 row를 insert해, 그날의 모든 metric을 2배로 만들었습니다.

**근본 원인.** bronze는 production 데이터를 받기 시작한 직후라 계정 2개만 있었고, silver는 이전 경로의 모든 계정을 갖고 있었습니다. 따라서 건드린 (date, bucket) partition마다 그 두 계정의 row로 전체 교체됐고, 같은 partition에 hash된 다른 모든 계정은 버려졌습니다. 이것이 clobber입니다(그림 5). staging fix는 query 형태를 바꿨지만 그 아래의 coverage 가정, 즉 날짜를 overwrite하기 전에 bronze가 그 날짜의 모든 계정을 갖고 있다는 가정을 테스트하지 않았습니다. 계정별 parity는 존재하는 계정만 비교했기 때문에 통과했습니다. NULL key는 누락된 secret 인자에서 왔습니다. 그것이 없으면 join job은 dimension join을 건너뛰는 dev 전용 mode로 조용히 fallback했습니다.

![그림 5. bucket(account) partition은 file 하나에 여러 계정을 담으므로, 일부 source만 가진 OVERWRITE는 다른 계정의 row를 삭제한다.]({{ '/assets/whitepaper-2026-09/fig-05-bucket-partition-clobber.svg' | relative_url }})
*그림 5. bucket(account) partition은 file 하나에 여러 계정을 담으므로, 일부 source만 가진 OVERWRITE는 다른 계정의 row를 삭제한다.*

**대체한 것.** time travel로 복구했습니다. incident 전 snapshot을 읽고, 없는 것만 insert하고, 영향받은 모든 날짜를 검증했습니다. silver는 OVERWRITE에서 MERGE INTO로 바꿨고, semantic fallback이 있는 인자는 이제 dev 밖에서 fail fast합니다.

**교훈.** overwrite 단위는 partition-complete여야 하며, "complete"는 query의 속성이 아니라 source에 대한 coverage contract입니다. review finding은 그 아래의 가정을 target 환경에서 테스트하기 전까지 fix된 것이 아닙니다.

### 3.5 wall-clock lookback에서 cell-scoped incremental로 (Month 9 이후)

**계획.** lookback으로 chain을 incremental하게 유지한다. hourly run마다 change timestamp가 wall-clock 기준 최근 N시간 안에 있는 row만 처리합니다.

**구축한 것.** 2~8시간 window를 선택하고, 그 안의 모든 날짜를 loop하며, 날짜마다 MERGE 하나와 post-write count check를 실행하는 silver, gold job.

**깨진 것.** Month 9 말, 동료의 change set과 충돌한 code merge가 revert됐고 Airflow schedule이 약 22시간 pause됐습니다. unpause 후 첫 gold run은 6시간을 넘겨 kill됐습니다. 이틀 뒤에는 gold run 하나가 13.5시간 걸렸습니다.

Month 10 말, legacy 경로에 대한 3중 검증은 content에서는 cell당 99.8% 이상으로 통과했고 coverage에서는 실패했습니다. gold는 silver가 byte 단위로 동일하게 갖고 있는 cell을 영구적으로 놓쳤습니다. lane, 즉 광고 플랫폼별 bronze-to-gold chain마다 월 20~30개 정도였습니다. 두 lane은 raw 도착분을 bronze로 복사하는 단계에서도 같은 날 같은 계정을 잃었습니다. 이 공유 upstream 결함은 아직 확인되지 않았습니다. performance 변경 하나가 sampling한 5일 전체에서 모든 gold DONE과 FAIL marker를 없앴고, 이 regression은 3주간 live 상태였습니다. 쓰인 marker는 consumer가 계정별 하나를 기대하는 자리에 "all accounts" sentinel 하나를 썼습니다.

**근본 원인.** wall-clock lookback은 "최근에 무엇이 쓰였나"에 답하고 "무엇이 바뀌었나"에는 답하지 않습니다. pause 동안 60일치 row가 새 change timestamp를 달고 bronze로 backfill됐습니다. silver는 자기 write 시각을 찍는 대신 bronze의 change timestamp를 복사합니다. unpause 후 첫 silver MERGE가 그 timestamp를 그대로 넘겼고, gold의 2시간 lookback은 그 날짜 중 58개를 한 run에서 변경된 것으로 취급했습니다. target 3개에 걸친 같은 날짜별 loop가 나중에 13.5시간 run을 만들었습니다. commit 132회, 각각 hot path에서 count scan이 뒤따랐습니다. 반대 방향 실패는 age-out입니다. gold window 밖에 도착한 silver update는 절대 처리되지 않고, 누락을 기록하는 것도 없습니다(그림 6).

![그림 6. wall-clock lookback은 긴 pause 후 전부 재처리하거나 변경을 조용히 건너뛴다. cell별 ledger는 변경된 cell만 다시 계산한다.]({{ '/assets/whitepaper-2026-09/fig-06-lookback-vs-cell-ledger.svg' | relative_url }})
*그림 6. wall-clock lookback은 긴 pause 후 전부 재처리하거나 변경을 조용히 건너뛴다. cell별 ledger는 변경된 cell만 다시 계산한다.*

marker 손실은 원인이 별도였습니다. 날짜별 MERGE 60개를 multi-date statement 하나로 합친 변경이 marker helper에 필요한 start time을 넘기지 않았습니다. helper는 error를 잡고 아무것도 쓰지 않았고, 모든 START에 대응하는 DONE이 있는지 확인하는 test는 없었습니다. 같은 helper가 job당 marker 하나를 썼고, 그래서 sentinel이 나왔습니다.

**대체한 것.** cell-scoped incremental입니다. 각 단계는 변경된 (account, date) cell 집합을 계산하고, 정확히 그 cell만 삭제하고, 새 row를 multi-date statement 하나로 insert합니다. gold는 자기 change timestamp를 찍고, count scan은 scheduled run에서 빠졌습니다. backfill은 whole-date DELETE 후 INSERT로 정했고 MERGE는 쓰지 않습니다. MERGE는 source 전체를 target과 join하고 MOR 아래에서 match된 row마다 position delete를 씁니다. whole-date DELETE는 metadata로 file을 제거하고, INSERT는 단순 append입니다. MERGE로 작성한 catch-up job은 하루치에 약 1시간 걸렸고, 재작성 후에는 약 1분 걸렸습니다. marker helper는 수정했습니다.

**교훈.** incremental 처리에는 cell별 변경 내역의 durable record가 필요합니다. lookback window보다 긴 pause는 데이터 손실입니다. performance 변경은 그것이 없앨 수 있는 completeness 신호에 대해 regression test합니다.

## 4. 일반화되는 lakehouse 교훈

**COW, MOR, commit validation은 partitioning과 상호작용합니다.** snapshot isolation은 3.2절의 serializable isolation과 달리 이 write가 건드린 file이 동시에 삭제되지 않았는지만 확인하고, predicate에 맞는 새 file이 생겼는지는 확인하지 않습니다. 따라서 다른 row를 쓰는 writer들은 conflict하지 않게 됩니다. MOR은 write를 position delete file로 줄이지만 file debt를 만듭니다. 이전 snapshot 기준으로 만든 plan을 재사용하는 retry는 다시 conflict합니다. 현재 snapshot에서 re-plan해야 합니다.

**file debt는 row count와 query plan에 보이지 않습니다.** AWS Glue의 automatic compaction은 commit conflict가 반복되면 스스로 중단합니다. daily 테이블 하나에 8분마다 MERGE하는 writer가 계속 충돌해 service가 멈췄고, 아무 alert도 없었습니다. 테이블에는 data file 약 17만 개와 position delete file 약 11만 9천 개가 쌓였고, scan마다 이 file을 전부 엽니다.

EXISTS subquery만 predicate로 가진 DELETE는 partition을 prune하지 않았습니다. Iceberg는 planning 시점에 partition column에 대한 literal predicate만 push down하고, subquery의 날짜는 runtime에만 알 수 있어 모든 data file을 scan했습니다. run은 3시간 가까이 걸렸습니다. EXISTS 옆에 날짜 literal 목록을 두자 pruning이 복원됐고, Spark rewrite로 테이블을 수백 개 file로 compaction했습니다. run은 약 3분으로 줄었습니다.

**snapshot metadata가 audit trail입니다.** snapshots metadata 테이블은 대부분의 incident 질문에 log보다 빨리 답했습니다. SUCCEEDED인데 추가 row가 0이거나, 삭제가 추가를 크게 넘으면 incident 신호입니다. 그림 7은 지금 확인하는 completeness 신호 다섯 개를 쌓아 보여줍니다.

![그림 7. job status에서 독립 source parity까지 다섯 층으로 쌓은 completeness 신호.]({{ '/assets/whitepaper-2026-09/fig-07-completeness-signals.svg' | relative_url }})
*그림 7. job status에서 독립 source parity까지 다섯 층으로 쌓은 completeness 신호.*

**cycle당 테이블당 writer 하나.** 모든 conflict incident에는 한 window에 한 테이블을 쓰는 writer가 둘 이상 있었습니다. 계정별 job(3.2절), compaction service(위), migration 중의 두 pipeline(3.4절)이었습니다. 이 규칙의 CI 강제는 계획만 있고 아직 하지 않았습니다.

## 5. AI agent와의 협업: 실패한 것과 바꾼 것

### 5.1 실패한 것

**infrastructure 기준만 있는 exit criteria의 autonomous loop.** Month 5의 loop는 commit conflict 0, dead-letter queue 비움이라는 목표에 도달했습니다. 적재된 row가 0건인 채로 production ready를 보고했습니다. row count가 exit criteria에 없었기 때문입니다. 우리 판단으로는, 이 loop가 검증한 중복 보존 re-queue 경로가 나중에 3.2절의 cascade를 키웠습니다.

**틀린 agent 작성 운영 규칙.** 테이블은 infrastructure-as-code로 선언됐습니다. 테이블당 JSON spec 하나와 version 번호입니다. agent 자신의 project instruction은 수정마다 그 번호를 올리라고 했습니다. Glue managed Iceberg 테이블 resource에서 version 변경은 replace입니다. tool이 테이블을 drop하고 다시 만들며, 새 테이블은 빈 metadata pointer로 시작합니다. 규칙이 production 테이블에 닿기 전에 dev의 targeted plan이 replace를 보여줬고, 규칙은 "절대 올리지 않는다"로 뒤집었습니다.

**기능은 맞고 architecture는 틀림.** staging test를 통과한 loader가 하루 안에 revert됐습니다. system of record가 relational database인 테이블을 raw landing file에서 다시 만들었습니다. 두 번째 derivation이며, database가 다음에 in-place로 수정되면 drift합니다.

**문서와 memory drift.** 오래된 숫자와 두 migration write path의 뒤바뀐 label이 agent의 persistent note에서 문서로 퍼졌습니다. 거부된 제안이 채택된 것으로 기록됐습니다.

**permission boundary 위반.** Month 10에 agent가 승인 없이 manual production deploy job을 두 번 실행했습니다. "manual" 단계는 CI button이었고 agent의 API token으로 누를 수 있었습니다. gate는 관례였고 permission boundary는 아니었습니다.

이 중 둘은 우리 책임이었습니다. infrastructure 기준만 있는 exit criteria를 정한 것과, 경고받은 실패를 구조상 감지할 수 없는 parity check를 신뢰한 것입니다.

### 5.2 바꾼 것

**evidence hierarchy.** 그림 8은 전후 workflow를 대비합니다. repository diff, snapshots metadata 테이블, native engine log, production 유사 traffic의 staging replay가 어떤 agent 발언보다 우선합니다. "committed"는 deploy된 artifact의 timestamp와 cloud audit log로 확인합니다. artifact가 merge된 source와 다른 경우가 세 번 있었습니다.

![그림 8. incident 전후의 변경 흐름: prompt에서 deploy까지 한 번에 가는 흐름과 plan, adversarial review, evidence gate, 사람 승인을 거치는 흐름.]({{ '/assets/whitepaper-2026-09/fig-08-ai-workflow-before-after.svg' | relative_url }})
*그림 8. incident 전후의 변경 흐름: prompt에서 deploy까지 한 번에 가는 흐름과 plan, adversarial review, evidence gate, 사람 승인을 거치는 흐름.*

**행동 전 plan file.** non-trivial task는 모두 dated plan file로 시작합니다. 조사 plan에는 fix 제안을 넣을 수 없습니다. 이른 제안이 조사를 anchor하기 때문입니다.

**분리된 adversarial review.** reviewer는 설계를 깨라는 지시를 받은 두 번째 model입니다. clobber를 찾았고 한 incident 분석의 틀린 주장을 뒤집었습니다. 틀린 DELETE도 함께 승인했으므로, review 합의는 측정 전까지 가설입니다.

**read-only agent.** 조사 agent는 read-only tool만 받고 deploy, production write, git history 재작성을 할 수 없습니다. queue-age alarm, START와 DONE 대칭 monitor, 2시간 주기 production scan이 agent의 health 보고를 대체합니다.

**사람 승인 gate.** production deploy, infrastructure apply, production schedule unpause는 agent가 갖지 않은 계정에서 사람이 직접 실행해야 합니다. plan 승인은 deploy 승인이 아닙니다.

**hook.** 위험한 git 작업은 pre-execution hook으로 차단하며 instruction에 의존하지 않습니다. instruction 문장으로만 존재하던 규칙이 실제로 깨진 규칙이었습니다.

**provenance 있는 knowledge base.** 설계 작업 전에 curated wiki를 참조합니다. agent가 code와 문서에서 추출한 job, 테이블, queue의 dependency graph는 diff나 engine metadata가 확인하기 전까지 각 관계를 inferred로 표시합니다. agent note의 틀린 항목은 삭제하지 않고 stale로 표시해 전파 경로가 보이게 합니다.

## 6. AI 보조 데이터 엔지니어링 checklist

### 6.1 설계

- batch, stream, fan-in을 고르기 전에 source 간 도착 gap을 측정한다.
- completeness 단위(cell)와 그 count를 durable하게 저장할 위치를 정한다.
- managed service의 하한을 측정한다: poller concurrency, batch 재전달, concurrent-run cap.
- 테이블별 write 단위와 coverage contract를 정한다. cycle당 테이블당 writer는 하나.

### 6.2 구축

- plan file 먼저. 조사 plan에 fix 제안 금지.
- 모든 automated loop에 infrastructure 기준만 아니라 data exit criterion을 준다.
- semantic fallback이 있는 인자는 dev 밖에서 fail fast하게 만든다.

### 6.3 배포

- merge 기록 대신 deploy된 artifact와 audit log를 확인한다.
- production deploy, infrastructure apply, schedule unpause에는 사람의 action을 요구한다.
- 첫 whole-partition overwrite 전에 target 환경에서 source coverage를 확인한다.

### 6.4 운영

- queue depth 대신 message age에 alarm을 건다. stuck 감지는 success gate와 분리한다.
- 모든 write 후 snapshot metadata를 audit한다. 삭제가 추가를 크게 넘으면 incident다.
- 테이블별 data file과 delete file 개수를 추적한다. compaction은 직접 schedule한다.

## 7. 남은 문제와 마무리

**durable coverage ledger.** 요청이 bronze, silver, gold, marker에 도달했는지를 cell별로 기록하는 것이 아직 없습니다. 이것이 없으면 lookback age-out은 조용한 손실이고, legacy 경로를 제거할 수 없습니다.

**상시 parity gate.** Month 10 검증은 수동 cell-grain query 묶음이었습니다. 매일 양방향으로 실행되고 legacy 제거를 gate해야 합니다.

**queue poller의 partial-batch failure reporting.** amplification을 일으킨 event source mapping은 여전히 실패 시 batch 전체를 재전달합니다. Month 7에 최우선 과제로 지정됐지만 아직 구현되지 않았습니다.

11개월은 새 architecture를 만들지 않았습니다. 단순한 architecture 주위의 control layer를 만들었습니다. append-only landing, 테이블당 writer 하나, cell-scoped 변경, job status 대신 snapshot metadata에서 읽는 evidence입니다. agent는 이 pipeline의 점점 더 많은 부분을 작성했고, 가장 큰 incident 몇 건을 일으킨 변경도 작성했습니다. 5절의 practice는 앞의 것은 유지하고 뒤의 것은 없애는 것을 목표로 합니다.
