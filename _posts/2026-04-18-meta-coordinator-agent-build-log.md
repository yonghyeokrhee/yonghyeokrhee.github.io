---
layout: post
title: "meta-coordinator를 만든 이유와 실제 설계 기록"
date: 2026-04-18 02:30:00 +0900
description: "CS와 엔지니어링 이슈를 구조화해서 처리하는 OpenClaw 기반 triage agent, meta-coordinator를 어떻게 설계했는지 정리했다."
tags: ["openclaw", "agent", "triage", "cs", "linear", "automation"]
topic: "AI"
category: "AI"
featured: false
---

최근에 `meta-coordinator`라는 에이전트를 만들었다.

이 에이전트의 목적은 단순하다. 고객 문의나 운영 이슈처럼 원문이 제각각인 입력을 받았을 때, 그걸 바로 실행 가능한 형태의 **운영 이슈 레코드**로 바꾸는 것이다.

처음 문제의식은 꽤 현실적이었다.

CS나 운영 이슈는 보통 이렇게 들어온다.

- 결제는 됐는데 권한이 안 열린다
- 웹훅이 늦게 들어오는 것 같다
- 특정 사용자가 팀 워크스페이스에 못 들어간다
- 슬랙 리포트 수치가 이상하다
- 아무도 답을 안 하고 있는데 고객 영향은 계속된다

이런 메시지는 사람 눈에는 익숙하지만, 시스템으로 넘기기엔 너무 느슨하다. 애매한 표현이 많고, 누가 봐야 하는지도 바로 안 보이고, 무엇이 사실이고 무엇이 추측인지 섞여 있다.

그래서 내가 원한 건 "대답을 잘하는 챗봇"이 아니라, **운영팀이 바로 이어받을 수 있게 문제를 구조화하는 coordinator**였다.

---

## meta-coordinator가 맡는 역할

`meta-coordinator`는 가벼운 CS/엔지니어링 triage agent다.

핵심 책임은 아래처럼 잡았다.

- 먼저 issue skeleton을 만든다
- 들어온 내용을 짧게 요약한다
- category를 분류한다
- severity를 보수적으로 추정한다
- 가장 가능성 높은 module을 추론한다
- primary owner와 backup owner를 제안한다
- 상태를 `NEW -> TRIAGED -> ASSIGNED -> RESOLVED`로 관리한다
- 응답이 끊기면 no-response follow-up 문구까지 만든다
- 이 과정을 Linear 같은 이슈 트래커나 로컬 로그에 남긴다

핵심은 "문제를 해결하는 척" 하지 않는 것이다.

이 에이전트는 원인 분석을 과장하지 않는다. 대신 지금 시점에서 **무엇을 알고 있고, 무엇이 비어 있고, 어디로 보내야 하는지**를 명확하게 만드는 데 집중한다.

---

## 왜 skeleton-first가 중요했나

이 에이전트에서 가장 먼저 고정한 원칙은 skeleton-first였다.

즉, 어떤 입력이 들어와도 바로 아래 구조부터 채우게 했다.

## Issue Skeleton
- Customer Issue:
- Reported Symptom:
- Product/Plan:
- Time First Noticed:
- Scope:
- Payment/Order Reference:
- Customer Identifier:
- Current Impact:
- Known Signals:
- Missing Critical Info:

이 구조를 먼저 강제한 이유는 간단하다.

운영 이슈는 길게 설명하는 것보다, **중요 필드가 비어 있는지 보이는 것**이 더 중요할 때가 많다. 예를 들어 결제 문제처럼 들리지만 실제로는 권한 전파 문제일 수도 있고, 반대로 권한 이슈처럼 보여도 업스트림 웹훅 장애일 수도 있다.

그런데 skeleton 없이 요약부터 해버리면, 모델이 그럴듯한 한 문단을 만든 뒤 중요한 누락 정보를 가려버리기 쉽다.

그래서 순서를 바꿨다.

1. 빈칸부터 만든다
2. 명시된 사실만 채운다
3. 모르는 건 `unknown`으로 남긴다
4. 그 다음에만 요약과 분류를 한다

이 방식은 화려하진 않지만, 실제 triage에서는 훨씬 강했다.

---

## Facts / Guesses / Missing Info를 분리한 이유

운영 이슈를 다루다 보면 가장 위험한 순간은 "그럴듯한 추측이 사실처럼 굳는 순간"이다.

그래서 meta-coordinator에는 항상 아래 섹션을 강제했다.

## Facts / Guesses / Missing Info
- Facts:
- Guesses:
- Missing Info:

이건 작아 보이지만 실제로는 에이전트 품질을 많이 바꿨다.

예를 들어,

- Facts: 결제 완료 후 워크스페이스 접근이 안 된다고 고객이 말했다
- Guesses: entitlement-sync 또는 workspace-membership-sync 지연 가능성
- Missing Info: 결제 reference, affected seats 수, 재현 시각, 동일 증상 계정 존재 여부

이렇게 분리해두면, 사람이 이어받을 때도 훨씬 안전하다. 특히 엔지니어링 팀으로 handoff할 때 "무엇이 추정인지"가 드러나는 게 중요했다.

---

## 상태 머신은 일부러 단순하게 만들었다

처음엔 더 많은 상태를 넣고 싶었다. 예를 들어 waiting, blocked, monitoring, escalated 같은 것들이다.

그런데 MVP 단계에서는 오히려 상태가 많아질수록 흐려졌다. 그래서 아래 4개만 허용했다.

- `NEW`
- `TRIAGED`
- `ASSIGNED`
- `RESOLVED`

이렇게 단순화하니 장점이 분명했다.

- 새 이슈는 일단 `NEW`
- 구조화와 요약이 끝나면 `TRIAGED`
- owner 제안이 충분히 가능하면 `ASSIGNED`
- 명시적 해결 확인이 있을 때만 `RESOLVED`

중요한 건 **침묵을 해결로 착각하지 않게 만든 점**이다. 답이 없다고 상태를 내리지 않고, no-response follow-up 로직을 따로 두었다.

---

## no-response follow-up을 넣은 이유

실무에서 진짜 자주 보는 패턴은 "문제가 사라진 게 아니라, 아무도 답을 안 하고 있는 상태"다.

그래서 meta-coordinator는 active issue에서 업데이트가 끊기면 그냥 멈추지 않게 했다.

예를 들어 high severity 이슈에서 응답이 없으면,

- 짧은 공백: primary owner에게 status check 요청
- 중간 공백: backup owner 포함, ETA와 mitigation status 요청
- 긴 공백: escalation 또는 incident coordination 권고

이건 단순한 문구 생성 이상으로 중요했다. 에이전트가 침묵을 정상으로 오해하지 않도록 만드는 운영 규칙이기 때문이다.

---

## Linear 연동까지 고려한 이유

처음부터 로컬 로그만으로 끝낼 수도 있었다. 실제로 skill 문서에는 두 가지 durable record 옵션을 넣었다.

1. issue tracker 기반
2. log-only 기반

그런데 실사용을 생각하면 결국 팀이 보는 시스템으로 연결되어야 했다. 그래서 Linear workflow도 같이 정리했다.

현재 매핑은 이렇게 잡았다.

- `TRIAGED -> Backlog`
- `ASSIGNED -> In Progress`
- `RESOLVED -> Done`

그리고 우선순위도 간단하게 맵핑했다.

- `high -> 2`
- `medium -> 3`
- `low -> 4`

이렇게 해두면 에이전트가 만든 결과물이 단순한 텍스트 답변이 아니라, 실제 이슈 관리 도구에 들어갈 준비가 된 형태가 된다.

---

## 결과적으로 만든 것은 "답변기"보다 "정리기"에 가깝다

이 작업을 하면서 점점 더 분명해진 건, 이런 종류의 에이전트는 똑똑한 척 답하는 것보다 **애매함을 잘 정리하는 능력**이 더 중요하다는 점이었다.

meta-coordinator는 아래를 잘하도록 설계했다.

- 문제를 짧게 정리한다
- category와 severity를 보수적으로 붙인다
- 근거 없는 root cause를 만들지 않는다
- 누가 보면 좋을지 제안한다
- 상태 전이를 단순하게 유지한다
- 응답 공백이 생기면 follow-up까지 이어간다

이게 화려한 agent 데모는 아닐 수 있다. 하지만 실제 팀 운영에서는 오히려 이런 에이전트가 오래 쓸 만하다.

---

## 앞으로 더 하고 싶은 것

지금 버전은 의도적으로 가볍다. 하지만 다음 단계에서는 이런 것들을 붙여보고 싶다.

- 실제 Linear issue 생성과 코멘트 자동화
- 케이스별 stable case id 관리
- 고객 영향 범위 추정 고도화
- 반복 이슈 패턴 감지
- CS 메시지 원문과 엔지니어링 요약 간의 변환 품질 평가
- no-response follow-up의 시간 기반 자동화

특히 마지막은 중요하다. triage는 한 번 잘하는 것도 중요하지만, **중간에 잊히지 않게 만드는 것**이 더 중요하기 때문이다.

---

## 마무리

`meta-coordinator`를 만들면서 내가 원한 건 만능 에이전트가 아니었다.

대신, 사람이 실제로 운영할 때 덜 흔들리는 기본기를 가진 에이전트를 만들고 싶었다.

- 구조를 먼저 만들고
- 사실과 추측을 분리하고
- 상태를 단순하게 유지하고
- 침묵을 진행으로 착각하지 않는 것

결국 이 에이전트는 문제를 해결하는 주인공이라기보다, **문제가 제대로 다뤄지게 만드는 운영 정리자**에 가깝다.

그리고 지금은 그 역할이 꽤 마음에 든다.
