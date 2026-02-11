---
layout: post
title: '[백준/Python] 23081번 오델로'
date: 2025-05-04 13:32:40 +0000
description: 'n = int(input()) board = [list(input()) for _ in range(n)] arr = [[0] * n for _ in range(n)]  dy = [0, -1, 0, 1, 1, -1, 1, -1] dx = [1, 0, -1, 0, -1,  '
tags: ["백준", "오델로", "완탐"]
topic: '알고리즘 인터뷰'
category: '알고리즘 인터뷰'
cover: ""
featured: false
original_url: "https://velog.io/@yonghyeokrhee/백준Python-23081번-오델로"
---

```python
n = int(input())
board = [list(input()) for _ in range(n)]
arr = [[0] * n for _ in range(n)]

dy = [0, -1, 0, 1, 1, -1, 1, -1]
dx = [1, 0, -1, 0, -1, 1, 1, -1]


def findblack(i: int, x, y):
    """
    정해진 방향으로 진행했을 때 백돌을 잡을 수 있다면 백돌의 개수를 반환하는 함수이다
    """
    ny = y
    nx = x
    count = 0
    while board[ny][nx] == 'W':
        ny += dy[i]
        nx += dx[i]
        if nx < 0 or nx >= len(board) or ny < 0 or ny >= len(board):
            return 0
        count += 1
    if board[ny][nx] == 'B':
        return count
    else:
        return 0

for j in range(n):
    for i in range(n):
        if board[j][i] == 'W' or board[j][i] == 'B':
            continue
        if board[j][i] == '.':
            for m in range(8):
                nx = i + dx[m]
                ny = j + dy[m]
                if nx < 0 or nx >= len(board) or ny < 0 or ny >= len(board):
                    continue
                elif board[ny][nx] == 'W' and board[j][i] == '.':  # valid
                    arr[j][i] += findblack(m, nx, ny)
                    
mx = 0
x = 0
y = 0
for j in range(n):
    for i in range(n):
        if int(arr[j][i]) > mx:
            mx = int(arr[j][i])
            x = i
            y = j
if mx == 0:
    print("PASS")
else:
    print(f"{x} {y}")
    print(mx)
  

---

원문: [Velog 포스트](https://velog.io/@yonghyeokrhee/백준Python-23081번-오델로)
