# Lecture: Connecting a Web Application to MySQL (80 min)

Course: Database Systems (300-level). Demo project: this repository (`app.py`, `schema.sql`).
Prerequisites: SQL DDL/DML, joins, ACID, basic Python.

## Objectives
Students can (1) explain the browser / app server / DBMS architecture, (2) create a
least-privilege MySQL account, (3) pool and release connections correctly,
(4) implement CRUD with parameterized queries, (5) demonstrate and prevent SQL injection,
(6) use transactions and handle database errors.

## Timeline
| Min | Segment | Mode | Files |
|---|---|---|---|
| 0-5 | Hook and architecture | Lecture | none |
| 5-15 | Schema, constraints, least-privilege user | Demo | `schema.sql` |
| 15-25 | Driver, credentials, pooling | Lecture + code | `.env.example`, pool in `app.py` |
| 25-33 | SQL injection vs. parameterized queries | Demo | `run()` |
| 33-58 | Walk through and run the app | Live demo | `app.py`, `templates/` |
| 58-60 | Stretch | | |
| 60-68 | Transactions, errors, pitfalls | Lecture | `db_error_message()` |
| 68-76 | Pair exercise | Pairs | README exercises |
| 76-80 | Recap and exit ticket | Discussion | |

## 1. Hook and architecture (0-5)
Ask: "How does a click become a SELECT?" Draw
`Browser -> Flask (routes + SQL) -> driver over TCP 3306 -> MySQL`.
The application is the database client; a connection is a costly, limited, authenticated session.
CRUD maps to INSERT/SELECT/UPDATE/DELETE and to HTTP POST/GET/POST/POST.

## 2. Schema and least privilege (5-15)
Open `schema.sql`. Point out `NOT NULL`, `UNIQUE`, `ENUM`, defaults, `ON UPDATE CURRENT_TIMESTAMP`, and the
index on `role`. Constraints are the last line of defense, so app validation is not enough.
The `webapp` account has only SELECT/INSERT/UPDATE/DELETE on one table: ask what an injected `DROP TABLE` does now.

## 3. Connections (15-25)
Driver -> parameters -> session -> cursor -> result -> close. Show `.env` (never in Git) and the pool.
Ask: pool size 5, 50 simultaneous requests? (They queue or fail; size against `max_connections`.)
Show `/health` to prove connectivity.

## 4. Injection demo (25-33)
Temporarily change the search query in `index()` to an f-string containing `q`, then search
`' OR '1'='1`: every row returns. Revert to placeholders and repeat: no results.
Placeholders carry values only; identifiers (`ORDER BY`) need a whitelist, which is what `SORTABLE` does.

## 5. Live demo checklist (33-58)
1. List page: search, sort by column headers.
2. Add a user, then verify with `SELECT * FROM users;` in the MySQL shell.
3. Add a duplicate email: UNIQUE violation becomes a friendly message (`db_error_message`).
4. Edit a user; show `updated_at` changing automatically.
5. Delete a user (POST only; explain why GET must never modify data).
6. Report page: `COUNT`, `SUM`, `GROUP BY`; download the CSV.
7. Tamper with the CSRF token in browser dev tools: request rejected with 400.

## 6. Transactions, errors, pitfalls (60-68)
`run()` commits explicitly and rolls back on error; the driver defaults to autocommit off,
so a forgotten `commit()` silently loses writes. For multi-statement work use
`conn.start_transaction()` ... `commit()` / `rollback()` (all or nothing).

| Pitfall | Consequence | Fix |
|---|---|---|
| Credentials in source | Leaks | Env vars / secrets manager |
| Connection never released | Pool exhaustion | `finally: conn.close()` |
| String-built SQL | Injection | Placeholders + whitelist |
| Connecting as root | Total compromise | Least privilege |
| Raw DB errors shown to users | Information leak | Log details, show generic message |
| N+1 queries, no LIMIT | Slow pages | JOIN, pagination, indexes |

## 7. Pair exercise (68-76)
Add a `departments` table with a foreign key (`ON DELETE RESTRICT`), a department dropdown on the form,
and a "users per department" block on the report. Which privileges does `webapp` now need?

## 8. Exit ticket (76-80)
1. Why can't a placeholder be used for a column name in `ORDER BY`?
2. What happens under load if `conn.close()` is never called?
3. Name a defense against SQL injection besides parameterization.

Answers: (1) Placeholders bind values after parsing; identifiers are part of the statement structure, so whitelist.
(2) Pool empties; later requests block or fail; the server can hit `max_connections`.
(3) Least privilege, input allowlisting, ORM/stored procedures with parameters, no raw errors, monitoring.

## Instructor notes
- Verify MySQL 8.0+ and run the demo end-to-end beforehand.
- If behind schedule, shorten section 3 and give section 6 as a handout.
- Alternative setup: `docker run -e MYSQL_ROOT_PASSWORD=... -p 3306:3306 mysql:8`.
