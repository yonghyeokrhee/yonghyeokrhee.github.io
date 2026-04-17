---
layout: post
title: "Openclaw에서 Meta-Agent 운영하고 오픈소스 배포하기"
date: 2026-04-18 02:30:00 +0900
description: "OpenClaw에서 고객 문의와 운영 이슈를 다루는 meta-agent를 만들고, 이를 GitHub Template과 ClawHub skill로 정리해 배포한 과정을 정리했다."
tags: ["openclaw", "agent", "triage", "cs", "linear", "clawhub"]
topic: "agent"
category: "agent"
featured: false
---

최근에 `meta-coordinator` 라는 agent를 만들었다.

출발점은 단순했다. 고객 문의나 운영 이슈처럼 제각각 들어오는 입력을, 바로 다음 액션으로 연결 가능한 형태로 바꾸고 싶었다.

예를 들면 아래와 같은 것들이다.

- 결제는 됐는데 권한이 열리지 않는다
- webhook이 늦게 들어오는 것 같다
- 특정 사용자가 workspace에 접근하지 못한다
- 아무도 답을 안 하고 있는데 고객 영향은 계속되고 있다

이런 문장들은 사람 눈에는 익숙하지만 운영 관점에서는 불완전하다. 누가 봐야 하는지 바로 안 보이고, 무엇이 사실인지와 추측이 섞여 있으며, severity도 애매하다.

그래서 내가 만들고 싶었던 것은 똑똑하게 답변하는 챗봇이 아니라, **운영팀이 바로 이어받을 수 있도록 문제를 정리하는 agent** 였다.

## meta-coordinator의 역할

이 agent가 하는 일은 아래와 같다.

1. issue skeleton을 먼저 만든다
2. 들어온 내용을 짧게 요약한다
3. category를 분류한다
4. severity를 보수적으로 추정한다
5. 가장 가능성 높은 module을 추론한다
6. primary owner와 backup owner를 제안한다
7. 상태를 `NEW -> TRIAGED -> ASSIGNED -> RESOLVED` 로 관리한다
8. 응답이 끊기면 no-response follow-up 문구도 만든다
9. 이 과정을 tracker나 로컬 로그에 남긴다

핵심은 문제를 해결하는 척 하지 않는 것이다. root cause를 단정하지 않고, 지금 시점에서 **무엇을 알고 있고, 무엇이 비어 있으며, 어디로 보내야 하는지**를 분명하게 만드는 쪽에 집중했다.

## skeleton-first를 가장 먼저 고정한 이유

이 agent에서 가장 먼저 정한 것은 skeleton-first 원칙이다. 어떤 입력이 오더라도 아래 구조부터 채우게 했다.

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

운영 이슈는 긴 설명보다 중요한 칸이 비어 있는지가 더 중요할 때가 많다. 결제 문제처럼 보이지만 실제로는 권한 전파 문제일 수 있고, 반대로 권한 문제처럼 보여도 upstream webhook 장애일 수 있다.

그런데 skeleton 없이 요약부터 해버리면 모델이 그럴듯한 문단을 만들고, 중요한 누락 정보를 가려버리기 쉽다. 그래서 순서를 고정했다.

1. 빈칸부터 만든다
2. 명시된 사실만 채운다
3. 모르는 것은 `unknown` 으로 남긴다
4. 그 다음에 요약과 분류를 한다

화려한 방식은 아니지만 실제 triage에서는 이게 더 강했다.

## Facts / Guesses / Missing Info 를 분리한 이유

운영 이슈를 다룰 때 가장 위험한 것은 추측이 사실처럼 굳는 순간이다. 그래서 아래 섹션을 항상 강제했다.

## Facts / Guesses / Missing Info
- Facts:
- Guesses:
- Missing Info:

예를 들면 이런 식이다.

- Facts: 결제 완료 후 workspace 접근이 안 된다고 고객이 말했다
- Guesses: entitlement-sync 또는 workspace-membership-sync 지연 가능성
- Missing Info: 결제 reference, affected seats 수, 재현 시각, 동일 증상 계정 존재 여부

이렇게 분리하면 사람이 이어받을 때도 훨씬 안전하다. 특히 engineering handoff 에서 무엇이 추정인지 드러나는 것이 중요했다.

## 상태 머신을 단순하게 둔 이유

처음에는 더 많은 상태를 넣고 싶었다. waiting, blocked, monitoring, escalated 같은 것들 말이다. 하지만 MVP에서는 오히려 상태가 많아질수록 흐려졌다. 그래서 아래 네 개만 허용했다.

- `NEW`
- `TRIAGED`
- `ASSIGNED`
- `RESOLVED`

이렇게 두니 오히려 명확했다.

- 새 이슈는 일단 `NEW`
- 구조화와 요약이 끝나면 `TRIAGED`
- owner 제안이 충분히 가능하면 `ASSIGNED`
- 명시적 해결 확인이 있을 때만 `RESOLVED`

중요한 것은 침묵을 해결로 착각하지 않게 한 점이다. 답이 없다고 상태를 내리지 않고 no-response follow-up 로직을 따로 두었다.

## no-response follow-up 이 필요한 이유

실무에서 자주 보는 패턴은 문제가 사라진 것이 아니라 아무도 답을 안 하고 있는 상태다. 그래서 active issue에서 업데이트가 끊기면 그냥 멈추지 않게 했다.

예를 들어 high severity 이슈에서 응답이 없으면,

- 짧은 공백: primary owner에게 status check 요청
- 중간 공백: backup owner 포함, ETA와 mitigation status 요청
- 긴 공백: escalation 또는 incident coordination 권고

triage는 처음 한 번 잘 정리하는 것도 중요하지만, 그 다음에 **잊히지 않게 만드는 것**이 더 중요할 때가 많다.

## Linear 연동까지 고려한 이유

처음부터 로컬 로그만으로 끝낼 수도 있었다. 실제로 durable record 옵션은 두 가지로 두었다.

1. issue tracker 기반
2. log-only 기반

하지만 실제 사용을 생각하면 결국 팀이 보는 시스템으로 연결되어야 했다. 그래서 Linear workflow도 같이 정리했다.

현재 매핑은 아래와 같다.

- `TRIAGED -> Backlog`
- `ASSIGNED -> In Progress`
- `RESOLVED -> Done`

priority도 간단히 맵핑했다.

- `high -> 2`
- `medium -> 3`
- `low -> 4`

이렇게 해두면 agent가 만든 결과물이 단순한 답변이 아니라 실제 운영 흐름에 들어갈 준비가 된 산출물이 된다.

## 개인용 agent에서 GitHub Template으로

구조가 어느 정도 잡히고 나니 이걸 내 환경 안에만 두는 것이 아깝다는 생각이 들었다. 그래서 결국 [`meta-coordinator-agent-template`](https://github.com/yonghyeokrhee/meta-coordinator-agent-template) 저장소로 따로 정리했다.

여기에는 단순히 SKILL.md만 있는 것이 아니라 OpenClaw agent workspace를 바로 시작할 수 있도록 구성 파일들을 같이 넣었다.

- `AGENTS.md`
- `SOUL.md`
- `IDENTITY.md`
- `USER.md`
- `TOOLS.md`
- `SKILL.md`
- `INSTALL.md`
- tracker / log-only workflow reference 문서

에이전트는 프롬프트 한 장보다 **운영 맥락이 담긴 workspace 단위**로 배포하는 편이 더 재사용성이 높다고 느꼈다. 누군가가 이 저장소를 복사하면 설명만 읽는 것이 아니라 바로 실행 가능한 출발점을 얻게 된다.

## ClawHub skill로도 정리한 이유

같은 내용을 [`ClawHub의 meta-coordinator skill`](https://clawhub.ai/yonghyeokrhee/meta-coordinator) 로도 올렸다.

GitHub Template이 workspace 단위 배포라면, ClawHub skill은 더 가볍게 배포할 수 있는 형태다. 특히 triage 규칙처럼 instruction 자체가 핵심인 경우에는 skill 형태가 잘 맞는다.

- skeleton-first intake
- conservative triage
- facts / guesses / missing info 분리
- primary / backup owner 제안
- strict state machine
- tracker 또는 log-only 패턴

이런 것들은 코드라기보다 행동 계약에 가깝다. 그래서 skill로 공개해두면 다른 환경에서도 비교적 쉽게 가져다 쓸 수 있다.

결국 GitHub Template과 ClawHub skill은 같은 문제를 다른 층에서 푸는 방식이었다.

- GitHub Template: 실행 가능한 작업 공간
- ClawHub skill: 재사용 가능한 triage 규칙 묶음

## 마무리

이 작업을 하면서 점점 더 분명해진 것은, 이런 종류의 agent는 똑똑한 척 답하는 것보다 **애매함을 잘 정리하는 능력**이 더 중요하다는 점이었다.

`meta-coordinator` 는 아래를 잘하도록 설계했다.

- 문제를 짧게 정리한다
- category와 severity를 보수적으로 붙인다
- 근거 없는 root cause를 만들지 않는다
- 누가 보면 좋을지 제안한다
- 상태 전이를 단순하게 유지한다
- 응답 공백이 생기면 follow-up까지 이어간다

이게 화려한 agent demo는 아닐 수 있다. 하지만 실제 팀 운영에서는 오히려 이런 agent가 오래 쓸 만하다고 생각한다.

그리고 이번에는 여기서 끝나지 않고, 결국 이 구조를 GitHub Template과 ClawHub skill로까지 확장했다. 돌이켜보면 이 프로젝트의 핵심은 문제를 해결해주는 AI 자체라기보다, **문제가 제대로 다뤄지게 만드는 운영 구조를 배포 가능한 형태로 만든 것**에 더 가깝다.
