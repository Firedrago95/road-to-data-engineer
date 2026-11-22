-- 기존 시스템 원장
CREATE TABLE legacy_ledger (
    sale_id     BIGINT PRIMARY KEY,
    store_id    INT NOT NULL,
    product_id  INT NOT NULL,
    sale_date   DATE NOT NULL,
    amount      INT NOT NULL,
    status      VARCHAR(20) NOT NULL,
    created_at  TIMESTAMP NOT NULL
);

-- 신규 시스템 원장 (channel 컬럼 추가)
CREATE TABLE new_ledger (
    sale_id     BIGINT PRIMARY KEY,
    store_id    INT NOT NULL,
    product_id  INT NOT NULL,
    sale_date   DATE NOT NULL,
    channel     VARCHAR(20) NOT NULL,
    amount      INT NOT NULL,
    status      VARCHAR(20) NOT NULL,
    created_at  TIMESTAMP NOT NULL
);

-- 기존 시스템 일일 집계표 (유일 키: store_id, product_id, sale_date)
CREATE TABLE legacy_daily_agg (
    store_id     INT NOT NULL,
    product_id   INT NOT NULL,
    sale_date    DATE NOT NULL,
    total_amount INT NOT NULL,
    row_cnt      INT NOT NULL,
    snapshot_at  TIMESTAMP NOT NULL,
    PRIMARY KEY (store_id, product_id, sale_date)
);

-- 신규 시스템 일일 집계표 (유일 키: store_id, product_id, sale_date, channel)
CREATE TABLE new_daily_agg (
    store_id     INT NOT NULL,
    product_id   INT NOT NULL,
    sale_date    DATE NOT NULL,
    channel      VARCHAR(20) NOT NULL,
    total_amount INT NOT NULL,
    row_cnt      INT NOT NULL,
    snapshot_at  TIMESTAMP NOT NULL,
    PRIMARY KEY (store_id, product_id, sale_date, channel)
);

-- 1. 정상 일치 + 키/입도 차이 케이스 (2026-11-13)
INSERT INTO legacy_ledger VALUES
(1, 101, 201, '2026-11-13', 10000, 'PAID', '2026-11-13 10:00:00'),
(2, 101, 202, '2026-11-13', 15000, 'PAID', '2026-11-13 11:00:00'),
(3, 101, 202, '2026-11-13',  5000, 'PAID', '2026-11-13 11:05:00');

INSERT INTO new_ledger VALUES
(1, 101, 201, '2026-11-13', 'OFFLINE', 10000, 'PAID', '2026-11-13 10:00:00'),
(2, 101, 202, '2026-11-13', 'ONLINE',  15000, 'PAID', '2026-11-13 11:00:00'),
(3, 101, 202, '2026-11-13', 'OFFLINE',  5000, 'PAID', '2026-11-13 11:05:00');

-- 2. 집계 정의 차이(PAID vs 전체) + 원장 누락 + 값 불일치 (2026-11-14)
INSERT INTO legacy_ledger VALUES
(4, 101, 201, '2026-11-14', 25000, 'PAID',      '2026-11-14 14:00:00'),
(5, 101, 201, '2026-11-14', 10000, 'CANCELLED', '2026-11-14 14:10:00'),
(6, 102, 201, '2026-11-14', 40000, 'PAID',      '2026-11-14 12:00:00'),
(7, 103, 201, '2026-11-14', 50000, 'PAID',      '2026-11-14 15:00:00');

INSERT INTO new_ledger VALUES
(4, 101, 201, '2026-11-14', 'OFFLINE', 25000, 'PAID',      '2026-11-14 14:00:00'),
(5, 101, 201, '2026-11-14', 'OFFLINE', 10000, 'CANCELLED', '2026-11-14 14:10:00'),
-- sale_id 6 (store 102) 원장 누락
(7, 103, 201, '2026-11-14', 'OFFLINE', 45000, 'PAID',      '2026-11-14 15:00:00');

-- 3. 조회 시각 차이(23:50 cutoff) + 상쇄 차이 (2026-11-15)
INSERT INTO legacy_ledger VALUES
(8,  102, 201, '2026-11-15', 30000, 'PAID', '2026-11-15 23:55:00'),
(9,  103, 201, '2026-11-15', 20000, 'PAID', '2026-11-15 16:00:00'),
(10, 103, 202, '2026-11-15', 10000, 'PAID', '2026-11-15 16:05:00');

INSERT INTO new_ledger VALUES
(8,  102, 201, '2026-11-15', 'OFFLINE', 30000, 'PAID', '2026-11-15 23:55:00'),
(9,  103, 201, '2026-11-15', 'OFFLINE', 10000, 'PAID', '2026-11-15 16:00:00'),
(10, 103, 202, '2026-11-15', 'OFFLINE', 20000, 'PAID', '2026-11-15 16:05:00');

-- 기존 집계표 적재 (기준: status = 'PAID', 스냅샷 2026-11-16 00:05:00)
INSERT INTO legacy_daily_agg
SELECT
    store_id,
    product_id,
    sale_date,
    SUM(amount) AS total_amount,
    COUNT(*)    AS row_cnt,
    TIMESTAMP '2026-11-16 00:05:00' AS snapshot_at
FROM legacy_ledger
WHERE status = 'PAID'
  AND created_at <= TIMESTAMP '2026-11-16 00:05:00'
GROUP BY store_id, product_id, sale_date;

-- 신규 집계표 적재 (기준: status 무관 전체 합산, 스냅샷 2026-11-15 23:50:00)
INSERT INTO new_daily_agg
SELECT
    store_id,
    product_id,
    sale_date,
    channel,
    SUM(amount) AS total_amount,
    COUNT(*)    AS row_cnt,
    TIMESTAMP '2026-11-15 23:50:00' AS snapshot_at
FROM new_ledger
WHERE created_at <= TIMESTAMP '2026-11-15 23:50:00'
GROUP BY store_id, product_id, sale_date, channel;
