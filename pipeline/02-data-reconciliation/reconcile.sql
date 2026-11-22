-- 1단계: 좁은 키(store_id, sale_date) + INNER JOIN 함정 확인 (상품 엇갈림 6행 부풀림 & 102번 매장 누락)
-- SELECT
--     l.store_id,
--     l.sale_date,
--     l.product_id AS legacy_product,
--     n.product_id AS new_product,
--     n.channel,
--     l.total_amount AS legacy_amt,
--     n.total_amount AS new_amt
-- FROM
--     legacy_daily_agg l
-- JOIN new_daily_agg n ON l.store_id = n.store_id
--     AND l.sale_date = n.sale_date
-- ORDER BY l.sale_date, l.store_id;

-- 2단계: channel을 접어 유일 키(store_id, product_id, sale_date)를 맞춘 뒤 FULL OUTER JOIN으로 누락까지 확인
WITH
    new_aligned AS (
        SELECT
            store_id,
            product_id,
            sale_date,
            SUM(total_amount) AS total_amount,
            SUM(row_cnt) AS row_cnt
        FROM new_daily_agg
        GROUP BY
            store_id,
            product_id,
            sale_date
    )
SELECT
    COALESCE(l.store_id, n.store_id) AS store_id,
    COALESCE(l.product_id, n.product_id) AS product_id,
    COALESCE(l.sale_date, n.sale_date) AS sale_date,
    l.total_amount AS legacy_amt,
    n.total_amount AS new_amt,
    COALESCE(l.total_amount, 0) - COALESCE(n.total_amount, 0) AS diff_amt
FROM
    legacy_daily_agg l FULL OUTER
    JOIN new_aligned n ON n.store_id = l.store_id
    AND n.product_id = l.product_id
    AND n.sale_date = l.sale_date
ORDER BY sale_date, store_id, product_id;

-- 3단계: 원장 전체 비교 (조회 시각·집계 정의·원장 누락·값 불일치 확인)
SELECT 'legacy' AS src, sale_id, store_id, product_id, sale_date, '-' AS channel, amount, status, created_at
FROM legacy_ledger
UNION ALL
SELECT 'new' AS src, sale_id, store_id, product_id, sale_date, channel, amount, status, created_at
FROM new_ledger
ORDER BY sale_date, store_id, product_id, sale_id, src;

