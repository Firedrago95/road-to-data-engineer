-- 03. 통계가 비면 실행 계획이 어떻게 달라지나 (직접 채우기)
-- 들어가기: docker exec -it lab-pg-stats psql -U postgres

-- 표 둘: 자동 통계 수집을 끈다
CREATE TABLE store (store_id int, region text) WITH (autovacuum_enabled = False);
CREATE TABLE sales (sale_id int, store_id int, qty int) WITH (autovacuum_enabled = False);

-- 매장 100줄: region은 'r0'~'r4' 다섯 개
INSERT INTO store SELECT g, 'r' || (g % 5) FROM generate_series(1, 100) g;
-- 판매 50만 줄: store_id는 1~100에 고르게
INSERT INTO sales SELECT g, (g % 100) + 1, (g % 10) + 1 FROM generate_series(1, 1000000) g;

-- 통계가 정말 비었나 확인 (last_analyze가 비어 있으면 OK)
SELECT relname, last_analyze FROM pg_stat_user_tables;
