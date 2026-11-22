# 02. 두 표 대조에서 진짜·가짜 차이 가르기

- **일시**: 2026-11-22
- **목표**: 키 불일치·조회 시각 차이·집계 정의 차이(가짜 차이 3종)와 원장 누락·값 불일치(진짜 차이 2종)가 섞여 있을 때, 가짜 차이를 단계적으로 걷어내고 진짜 차이만 정확히 가려내는 대조 SQL을 직접 작성해 검증한다.

## 1. 실험 전 예측 (사용자 사전 작성)

### 예측 1. 대조 순서와 격리
> "가짜 차이를 일단 걸러내고 진짜 차이를 걸러야 할 것 같은데, 가짜 차이들을 일단 확인해야 진짜 다른 것들을 판정할 수 있을 것 같음. 근데 같이 했을 때 왜 안 되는지는 설명을 못하겠네."

### 예측 2. 키와 결과값의 함정
> 1. "같은 매장 같은 일자에 속하는 다른 상품들이 같은 걸로 묶여서 상품 간 차이 누락이 빠질 듯."
> 2. "집계만 봐도 안 되지. 누락 1개, 오탐 1개 섞이면 개수는 같아질 텐데."

## 2. 실험 환경

- **DBMS**: PostgreSQL 16 (`lab-reconciliation-db`, 포트 `5434`)
- **테이블 구성** ([init.sql](./init.sql)):
  - 원장: `legacy_ledger`, `new_ledger`
  - 일일 집계표: `legacy_daily_agg`, `new_daily_agg`

## 3. 실행 쿼리 및 실측 결과 ([reconcile.sql](./reconcile.sql))

### 1단계: 좁은 키(`store_id`, `sale_date`) + `INNER JOIN` 함정 확인
```sql
SELECT
    l.store_id,
    l.sale_date,
    l.product_id AS legacy_product,
    n.product_id AS new_product,
    n.channel,
    l.total_amount AS legacy_amt,
    n.total_amount AS new_amt
FROM legacy_daily_agg l
JOIN new_daily_agg n
  ON l.store_id = n.store_id AND l.sale_date = n.sale_date
ORDER BY l.sale_date, l.store_id;
```
```text
 store_id | sale_date  | legacy_product | new_product | channel | legacy_amt | new_amt 
----------+------------+----------------+-------------+---------+------------+---------
      101 | 2026-11-13 |            202 |         202 | OFFLINE |      20000 |    5000
      101 | 2026-11-13 |            202 |         202 | ONLINE  |      20000 |   15000
      101 | 2026-11-13 |            202 |         201 | OFFLINE |      20000 |   10000
      101 | 2026-11-13 |            201 |         202 | OFFLINE |      10000 |    5000
      101 | 2026-11-13 |            201 |         202 | ONLINE  |      10000 |   15000
      101 | 2026-11-13 |            201 |         201 | OFFLINE |      10000 |   10000
      101 | 2026-11-14 |            201 |         201 | OFFLINE |      25000 |   35000
      103 | 2026-11-14 |            201 |         201 | OFFLINE |      50000 |   45000
      103 | 2026-11-15 |            201 |         202 | OFFLINE |      20000 |   20000
      103 | 2026-11-15 |            201 |         201 | OFFLINE |      20000 |   10000
      103 | 2026-11-15 |            202 |         202 | OFFLINE |      10000 |   20000
      103 | 2026-11-15 |            202 |         201 | OFFLINE |      10000 |   10000
(12 rows)
```
- `product_id`를 빼고 조인하자 서로 다른 상품끼리 짝지어지며 `2026-11-13` `store 101`이 `2행 × 3행 = 6줄`로 부풀려짐.
- `INNER JOIN`을 사용했기 때문에 `new` 쪽에 없는 `store 102`는 결과에서 아예 사라짐.

### 2단계: `channel` 롤업 후 `FULL OUTER JOIN`으로 누락까지 확인
```sql
WITH new_aligned AS (
    SELECT
        store_id,
        product_id,
        sale_date,
        SUM(total_amount) AS total_amount,
        SUM(row_cnt) AS row_cnt
    FROM new_daily_agg
    GROUP BY store_id, product_id, sale_date
)
SELECT
    COALESCE(l.store_id, n.store_id) AS store_id,
    COALESCE(l.product_id, n.product_id) AS product_id,
    COALESCE(l.sale_date, n.sale_date) AS sale_date,
    l.total_amount AS legacy_amt,
    n.total_amount AS new_amt,
    COALESCE(l.total_amount, 0) - COALESCE(n.total_amount, 0) AS diff_amt
FROM legacy_daily_agg l
FULL OUTER JOIN new_aligned n
  ON n.store_id = l.store_id
 AND n.product_id = l.product_id
 AND n.sale_date = l.sale_date
ORDER BY sale_date, store_id, product_id;
```
```text
 store_id | product_id | sale_date  | legacy_amt | new_amt | diff_amt 
----------+------------+------------+------------+---------+----------
      101 |        201 | 2026-11-13 |      10000 |   10000 |        0
      101 |        202 | 2026-11-13 |      20000 |   20000 |        0
      101 |        201 | 2026-11-14 |      25000 |   35000 |   -10000
      102 |        201 | 2026-11-14 |      40000 |         |    40000
      103 |        201 | 2026-11-14 |      50000 |   45000 |     5000
      102 |        201 | 2026-11-15 |      30000 |         |    30000
      103 |        201 | 2026-11-15 |      20000 |   10000 |    10000
      103 |        202 | 2026-11-15 |      10000 |   20000 |   -10000
(8 rows)
```
- `2026-11-13`은 키·입도를 맞추자 `diff_amt = 0`으로 일치해 가짜 차이 ①(키 불일치) 제거 확인.
- `FULL OUTER JOIN`과 `COALESCE`로 `new_amt`가 비어 있는 `store 102` 2건(`11-14`, `11-15`)을 결과에서 잃지 않고 포착함.

### 3단계: 원장 전체 비교로 나머지 가짜 차이 2종과 진짜 차이 2종 분리
```text
  src   | sale_id | store_id | product_id | sale_date  | channel | amount |  status   |     created_at      
--------+---------+----------+------------+------------+---------+--------+-----------+---------------------
 legacy |       1 |      101 |        201 | 2026-11-13 | -       |  10000 | PAID      | 2026-11-13 10:00:00
 new    |       1 |      101 |        201 | 2026-11-13 | OFFLINE |  10000 | PAID      | 2026-11-13 10:00:00
 legacy |       2 |      101 |        202 | 2026-11-13 | -       |  15000 | PAID      | 2026-11-13 11:00:00
 new    |       2 |      101 |        202 | 2026-11-13 | ONLINE  |  15000 | PAID      | 2026-11-13 11:00:00
 legacy |       3 |      101 |        202 | 2026-11-13 | -       |   5000 | PAID      | 2026-11-13 11:05:00
 new    |       3 |      101 |        202 | 2026-11-13 | OFFLINE |   5000 | PAID      | 2026-11-13 11:05:00
 legacy |       4 |      101 |        201 | 2026-11-14 | -       |  25000 | PAID      | 2026-11-14 14:00:00
 new    |       4 |      101 |        201 | 2026-11-14 | OFFLINE |  25000 | PAID      | 2026-11-14 14:00:00
 legacy |       5 |      101 |        201 | 2026-11-14 | -       |  10000 | CANCELLED | 2026-11-14 14:10:00
 new    |       5 |      101 |        201 | 2026-11-14 | OFFLINE |  10000 | CANCELLED | 2026-11-14 14:10:00
 legacy |       6 |      102 |        201 | 2026-11-14 | -       |  40000 | PAID      | 2026-11-14 12:00:00
 legacy |       7 |      103 |        201 | 2026-11-14 | -       |  50000 | PAID      | 2026-11-14 15:00:00
 new    |       7 |      103 |        201 | 2026-11-14 | OFFLINE |  45000 | PAID      | 2026-11-14 15:00:00
 legacy |       8 |      102 |        201 | 2026-11-15 | -       |  30000 | PAID      | 2026-11-15 23:55:00
 new    |       8 |      102 |        201 | 2026-11-15 | OFFLINE |  30000 | PAID      | 2026-11-15 23:55:00
 legacy |       9 |      103 |        201 | 2026-11-15 | -       |  20000 | PAID      | 2026-11-15 16:00:00
 new    |       9 |      103 |        201 | 2026-11-15 | OFFLINE |  10000 | PAID      | 2026-11-15 16:00:00
 legacy |      10 |      103 |        202 | 2026-11-15 | -       |  10000 | PAID      | 2026-11-15 16:05:00
 new    |      10 |      103 |        202 | 2026-11-15 | OFFLINE |  20000 | PAID      | 2026-11-15 16:05:00
```
- **가짜 차이 ② (조회 시각 차이)**: `11-15` `store 102` (`sale_id 8`)는 양쪽 원장에 모두 `23:55:00`에 존재하나 `new_daily_agg`만 `23:50:00`에 마감되어 요약표에서 빠짐.
- **가짜 차이 ③ (집계 정의 차이)**: `11-14` `store 101` (`sale_id 4, 5`)은 원장은 동일하나 `legacy`는 `PAID`만, `new`는 `CANCELLED`까지 합산해 차이 발생.
- **진짜 차이 ① (원장 누락)**: `11-14` `store 102` (`sale_id 6`)는 `new_ledger`에 행 자체가 없음.
- **진짜 차이 ② (값 불일치)**: `11-14`·`11-15` `store 103` (`sale_id 7, 9, 10`)은 키·시각·상태가 모두 같은데 금액이 다름(`11-15`는 `+10,000`/`-10,000` 상쇄로 매장 합계만 보면 동일하게 보임).

## 4. 정리 및 한계점

- **대조 순서**: ① 키 맞추기 → ② 조회 시각 맞추기 → ③ 집계 정의 맞추기 순으로 가짜 차이를 하나씩 걷어내야, 마지막에 남는 원장 누락과 값 불일치를 진짜 차이로 판정할 수 있다.
- **실습 중 확인한 점**:
  1. 좁은 키 `INNER JOIN` 시 행 부풀림과 한쪽 누락 소실 발생 확인.
  2. 이미 집계된 표를 재집계할 때는 `COUNT(*)`가 아니라 `SUM(row_cnt)`를 써야 원천 건수가 보존됨을 확인.
  3. 대용량 환경에서는 원장 전수 대조 대신 가벼운 요약표로 이상 구간을 먼저 좁힌 뒤 원장을 확인한다.
- **이 실험으로 확인하지 못한 것 / 다음 단계**: `WITH`·`FULL OUTER JOIN`·`COALESCE`를 한 번에 다루는 데 난이도 과부하가 있었으므로, 다음에는 테이블 2개·원인 1개씩 쪼개어 기본 `SELECT`/`GROUP BY`/`JOIN`부터 단독으로 다시 작성해 검증한다.
