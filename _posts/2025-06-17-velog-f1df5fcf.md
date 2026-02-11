---
layout: post
title: 'AWS Lambda 로컬 개발 환경 (numpy 설치 주의사항)'
date: 2025-06-17 13:05:55 +0000
description: 'AWS Lambda는 Local에서 테스트 하기에 다소 까다로운 부분이 있다. 특히, Lambda의 환경을 Terraform 과 같은 IaC로 관리하고 있다면 더욱 그렇다. CICD를 통해 배포되기 전에는 Lambda의 환경을 정확하게 동일하게 local에 재현하기가  '
tags: ["aws", "aws lambda", "lambda", "local"]
topic: 'aws'
category: 'aws'
cover: "https://velog.velcdn.com/images/yonghyeokrhee/post/4a007995-2c92-4439-9553-811068ec1616/image.png"
featured: false
original_url: "https://velog.io/@yonghyeokrhee/AWS-Lambda-로컬-개발-환경-numpy-설치-주의사항"
---

AWS Lambda는 Local에서 테스트 하기에 다소 까다로운 부분이 있다.
특히, Lambda의 환경을 `Terraform` 과 같은 IaC로 관리하고 있다면 더욱 그렇다. CICD를 통해 배포되기 전에는 Lambda의 환경을 정확하게 동일하게 local에 재현하기가 어렵기 때문이다. 

AWS Lambda를 Local에서 테스트 하기 가장 좋은 방법은 SAM을 이용하는 것이다.

### SAM
sam 은 aws에서 관리하고 있는 open source다. 
특히 SAM은 aws lambda과 같은 serverless application을 IaC로 관리하는 것을 도와주는 프레임워크이다.

> AWS Serverless Application Model (AWS SAM) is an open-source framework for building serverless applications using infrastructure as code (IaC).
https://docs.aws.amazon.com/serverless-application-model/latest/developerguide/what-is-sam.html

sam을 이용해서 인프라를 배포할 때에는 cloudformation을 사용하게 되어있다. sam의 기본 구조가 cloudformation을 활용하여 만들어졌기 때문이다.

#### 주요 구성 요소
 SAM의 주요 구성 요소는 AWS SAM CLI와  AWS SAM project 두 가지로 구성되어 있다.
 SAM Project를 시작하기 위해서는 sam을 설치 한 후 `sam init` 를 프로젝트 폴더에서 실행한다.
 이 때 SAM을 구성하는 `template.yaml`이 생성된다. 
 
#### 주요 명령어
- sam build
	sam template을 이용하여 환경을 구성하게 된다. 이 때 주로 docker를 이용하는 것을 권장한다. 
- sam local
    sam의 큰 장점은 배포전에 local 테스트를 가능하도록 하는데 있다. 따라서 sam local 명령어는 배포 전 테스트를 가능하게 하며 `sam local invoke` 명령어는 lamdba를 테스트할 때 주로 사용된다.  
- sam remote invoke
	자원이 aws에 배포되어있다면 aws를 통해서 lambda 함수를 실행할 수 있게 해준다. 코드가 동일하다면 단지 어디에서 실해하는 것인지만 다르고 `sam local invoke` 과 같은 결과일 것이다. 

 >  [reference 문서](https://docs.aws.amazon.com/serverless-application-model/latest/developerguide/using-sam-cli-corecommands.html)

### lambda가 이미 aws에 배포되어 있는 상황
기존에 lambda가 sam 방식이 아닌 다른 방식으로 배포되어 있는 상황이 있을 수 있다. 예를 들어서 Terraform을 통해서 배포되어 있을 수 있다. 그런 경우는 먼저 Lambda의 Download를 통해서 sam template 형태로 내려 받아야 한다. `Download Both` 를선택하여 내려 받을 수 있다. local test를 위해서는 `template.yaml` 파일과 소스 코드 모두 내려 받아야 한다.

1. 내려 받은 위치에서 압축 파일을 해제 후 해당 directory로 이동
2. sam build 명령어를 수행 (격리된 환경에서의 test를 원할 경우 `sam build --use-container` 권장)	
	- /.aws-sam 폴더 아래에 build된 환경과 lambda 함수 파일이 생성됨
    - layer가 포함되어 있는 경우 layer 에서 사용되는 package를 별도로 requirements.txt 파일 생성 후 파일에서 필요한 패키지를 작성한다
    (template.yaml에 Layer에 존재한다면 사용하지 않을 것이므로 무시해도 된다)
4. `sam local invoke`를 수행하기 위해 docker desktop을 작동시킨 후 `sam local invoke`를 수행한다. (이때 기존 build와는 별도로 docker image를 build하는 작업을 다시 한번 수행하게 된다)

#### 개발 및 테스트
변경 사항이 발생할 때마다 `sam build` 를 통해서 소스 변경 내역을 반영하고 `sam local invoke` 명령어를 사용하여 테스트 결과를 확인할 수 있다. 


#### 배포 
개발 후 source가 변경되었다면 기존 lambda 소스를 수정하여 별도로 배포한다. 이 경우 기존 lambda가 sam으로 배포된 것이 아니라면 sam deploy를 통해 배포하는 것은 권장되지 않는다. 

### lambda를 aws에 아직 배포하지 않은 상황

1. `lambda 함수`와 `requirements.txt` 파일을 미리 작성 해 둔 뒤 `sam init` 명령어 입력 후 AWS Quick Start Templates(1)을 선택하여 template.yaml의 초안을 만든다. Custom Template을 작성할 수 있으면 해당 위치를 지정하면 되지만 처음에는 Custom Template을 작성하는것이 익숙하지 않기 때문에 Quick Start Templates를 사용하면 좋다. 이 중 1번을 선택한 뒤 template 내용을 세부적으로 변경할 수 있다. (Hello World Example에는 Event 항목으로 사용될 API Gateway 생성이 포함되어있는데 이 부분을 제거한다)
![](https://velog.velcdn.com/images/yonghyeokrhee/post/4a007995-2c92-4439-9553-811068ec1616/image.png)

2. quickstart시 지정 해둔 project name으로 폴더가 생성된다. 
3. 미리 작성해 둔 lambda 소스와 requirements.txt 를 {project_name}/hello_world/ 폴더 안쪽으로 복사하거나 덮어씌워서 변경한다. 
4. lambda가 배포되어 있었던 상태와 마찬가지로 `sam build` 이후 `sam local invoke`를 사용하여 테스트한다.
5. lambda를 배포하기 위해서 `sam deploy` 명령어를 사용한다. aws profile이 환경에 잡혀 있다면 lambda 자원이 클라우드로 배포될 것이다. 

---

원문: [Velog 포스트](https://velog.io/@yonghyeokrhee/AWS-Lambda-로컬-개발-환경-numpy-설치-주의사항)
