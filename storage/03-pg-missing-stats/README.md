# 03. DB 업그레이드 뒤 통계가 비면 실행 계획이 어떻게 달라지나

- 단계: 1 (SQL 중심 + Python 10줄 빈칸) · 목표 60분, 90분 넘으면 막힌 곳 한 줄 쓰고 멈춤
- 질문: 통계가 없을 때와 `ANALYZE` 뒤, 같은 조인 쿼리의 `EXPLAIN` 예상 줄 수·조인 방식이 어떻게 다른가?
- 가설: 통계가 없으면 예상 줄 수가 실제와 크게 어긋나고, 그 때문에 느린 조인 방식을 고른다
- 시작: __:__ · 끝: __:__

## 준비
```bash
docker --version
docker run -d --name lab-pg-stats -e POSTGRES_PASSWORD=lab -p 5434:5432 postgres:16
pip3 install "psycopg[binary]"
```
1. `init.sql`을 psql에서 실행 → 2. `python3 explain_twice.py`

## 결과
표: 매장 100줄(지역 r0~r4 각 20) · 판매 100만 줄 · 조건 `region = 'r1'`

| | 맨 위 계획 | store r1 예상 | 조인 결과 예상(rows=) |
|---|---|---|---|
| 통계 없음 | Gather(병렬 2) → Hash Join | 6 | 33,085 |
| ANALYZE 뒤 | Hash Join(단일) | 20 | 200,000 |

- 실제 줄 수: 조인 결과 200,000 · store r1 20 → ANALYZE 뒤 추정이 정확히 맞음
- 판매 전체는 통계 없이도 약 110만으로 비슷하게 짐작(파일 크기로 추정), 틀린 건 조건으로 걸러지는 비율
- 가설은 맞았나: 반만 맞음
  - ✓ 통계가 없으면 예상 줄 수가 크게 어긋남(조인 결과 약 6배 적게)
  - ✓ 틀린 추정 때문에 계획이 바뀜(병렬 ↔ 단일)
  - ✗ 「느린 조인 방식」은 이 크기에선 확인 못 함 — 조인 방식은 둘 다 Hash Join, 속도는 EXPLAIN만으론 모름
- 핵심: 통계가 비면 DB는 표 크기는 대충 알아도 조건으로 몇 줄 남을지 모르고, 그 오차가 조인을 거치며 커져 계획이 바뀐다
- 덤: ANALYZE 통계는 DB에 남는다 → 「통계 없음」을 다시 보려면 표를 지우고 다시 만들어야 했음
- 직접 쓴 것: `init.sql` 빈칸 5개 + qty 칸 식 · `explain_twice.py` 전체를 처음부터 다시 씀

## 안 해도 되는 것
- `EXPLAIN ANALYZE` 시간 재기 · 인덱스 튜닝

## 정리
docker rm -f lab-pg-stats
