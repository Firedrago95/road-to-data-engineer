import psycopg

conn = psycopg.connect("host=localhost port=5434 user=postgres password=lab", autocommit=True)
SQL = "EXPLAIN SELECT * FROM sales s JOIN store t ON s.store_id = t.store_id WHERE t.region = 'r1'"

def show(label):
    rows = conn.execute(SQL).fetchall()
    print(label)
    for r in rows[:10000]:
        print("  ", r[0])

show("통계 없음")
conn.execute("ANALYZE")
show("ANALYZE 뒤")