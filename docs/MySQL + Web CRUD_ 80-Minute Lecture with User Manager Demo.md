# Connecting a Web Application to MySQL: CRUD with the User Manager Demo

**Course:** Database Systems (300-level) | **Length:** 80 minutes | **Stack:** MySQL 8, Python 3, Flask, `mysql-connector-python` **Demo project:** `user-manager/` (this zip): `schema.sql`, `app.py`, `templates/`, `.env.example`

## Learning objectives

By the end of class, students can:

1. Explain the browser, app server, and DBMS architecture and where the database connection lives.
2. Create a least-privilege MySQL account and a schema with constraints.
3. Configure, pool, and release connections safely.
4. Implement Create, Read, Update, Delete with parameterized queries.
5. Demonstrate SQL injection and explain why placeholders and whitelists stop it.
6. Produce an aggregate report and use transactions and error handling.

**Prerequisites:** SQL DDL/DML, joins, GROUP BY, ACID, basic Python.

## Before class (15 minutes)

- [ ] MySQL 8.0+ running; run `mysql -u root -p < schema.sql`
- [ ] `pip install -r requirements.txt`; copy `.env.example` to `.env`; run `python app.py`
- [ ] Open `/health` (expect `{"database":"ok"}`), the user list, and `/report`
- [ ] Two windows ready: MySQL shell and browser, side by side
- [ ] Change the `webapp` password in both `schema.sql` and `.env`

## Timeline

| Min | Segment | Mode |
| --- | --- | --- |
| 0-5 | 1. Hook and architecture | Lecture |
| 5-14 | 2. Schema, constraints, least privilege | Demo |
| 14-24 | 3. Connections: credentials, pooling, `run()` | Lecture + code |
| 24-32 | 4. SQL injection vs. parameterized queries | Live attack |
| 32-40 | 5. READ: list, search, sort | Code walk |
| 40-46 | 6. CREATE and constraint errors | Code walk |
| 46-51 | 7. UPDATE | Code walk |
| 51-56 | 8. DELETE and CSRF | Code walk |
| 56-58 | Stretch break |  |
| 58-64 | 9. REPORT: aggregation and CSV | Code walk |
| 64-70 | 10. Transactions and pitfalls | Lecture + code |
| 70-77 | 11. Pair exercise | Pairs |
| 77-80 | 12. Recap and exit ticket | Discussion |

---

## 1. Hook and architecture (0-5)

**Ask:** "You have a perfect schema. How does a click in a browser become a `SELECT`?"

```
Browser --HTTP--> Flask (routes + SQL) --driver, TCP 3306--> MySQL
  forms/links        app.py                                   tables, constraints
```

- The browser never talks to the DBMS. **The application is the database client.**
- A connection is an authenticated, stateful session: slow to open, limited by `max_connections`.
- CRUD mapping: Create = INSERT (POST), Read = SELECT (GET), Update = UPDATE (POST), Delete = DELETE (POST).
- **Roadmap:** today we build trust in layers: the DB protects data (constraints, privileges), the app protects the DB (parameters, pooling), the web layer protects the app (CSRF).

## 2. Schema, constraints, least privilege (5-14)

Open `schema.sql` and point at each design decision:

```sql
CREATE TABLE users (
  user_id    INT AUTO_INCREMENT PRIMARY KEY,
  full_name  VARCHAR(100) NOT NULL,
  email      VARCHAR(120) NOT NULL UNIQUE,
  role       ENUM('student','instructor','admin') NOT NULL DEFAULT 'student',
  is_active  TINYINT(1) NOT NULL DEFAULT 1,
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  INDEX idx_users_role (role)
);

CREATE USER 'webapp'@'localhost' IDENTIFIED BY '...';
GRANT SELECT, INSERT, UPDATE, DELETE ON webdemo.users TO 'webapp'@'localhost';
```

**Talking points**

- `UNIQUE`, `NOT NULL`, `ENUM` are the last line of defense; app validation alone is never enough.
- `ON UPDATE CURRENT_TIMESTAMP`: the database maintains audit columns, not the app.
- The app account has four verbs on one table. **Ask:** "If an attacker injects `DROP TABLE users`, what happens?" (Access denied.)

**Demo:** in the MySQL shell, `SHOW GRANTS FOR 'webapp'@'localhost';` then try `DROP TABLE users;` as `webapp` and show the error.

## 3. Connections: credentials, pooling, `run()` (14-24)

Lifecycle: **driver, parameters, session, cursor, result, close.**

**Credentials come from the environment (`.env`), never from source or Git:**

```python
load_dotenv()
pool = pooling.MySQLConnectionPool(
    pool_name="webpool", pool_size=5,
    host=os.environ.get("DB_HOST", "localhost"),
    port=int(os.environ.get("DB_PORT", 3306)),
    user=os.environ["DB_USER"], password=os.environ["DB_PASSWORD"],
    database=os.environ["DB_NAME"],
)
```

**Why pool?** Each new connection costs a TCP handshake plus authentication. A pool opens a few connections once and lends them out. **Ask:** pool size 5, 50 simultaneous requests? (They queue, then fail; size against `max_connections` and workload.)

**One helper does all database work, so safety lives in one place:**

```python
def run(sql, params=(), *, fetch=False, commit=False):
    conn = pool.get_connection()
    cur = None
    try:
        cur = conn.cursor(dictionary=True)
        cur.execute(sql, params)
        if commit:
            conn.commit()
        return cur.fetchall() if fetch else cur.rowcount
    except Error:
        conn.rollback()
        raise
    finally:
        if cur:
            cur.close()
        conn.close()   # returns the connection to the pool
```

Point out: `finally` guarantees release; `rollback` on error; `commit` is explicit (the driver defaults to autocommit **off**, so forgetting it silently loses writes). **Demo:** visit `/health`; stop MySQL; refresh to see `503 {"database":"unreachable"}`; restart.

## 4. SQL injection vs. parameterized queries (24-32)

**Step 1, break it.** Temporarily edit `index()` so the search is built with an f-string:

```python
# DANGEROUS: for the demo only
run(f"SELECT * FROM users WHERE full_name LIKE '%{q}%'", fetch=True)
```

Search `zzz' OR '1'='1` and every user appears. Search `zzz' UNION SELECT user_id, email, full_name, role, is_active, created_at, updated_at FROM users -- ` and discuss data exfiltration. **Step 2, revert** to the real code and repeat the same input: zero results.

```python
run("SELECT * FROM users WHERE full_name LIKE %s OR email LIKE %s",
    (f"%{q}%", f"%{q}%"), fetch=True)
```

**Why it works:** SQL text and values travel separately; a value can never become syntax. **Limits of placeholders:** they bind *values*, not identifiers. That is why sorting uses a whitelist (next section). **Defense in depth:** the injected `DROP` fails anyway (Section 2); a raw database error is never shown to the user.

## 5. READ: list, search, sort (32-40)

```python
SORTABLE = {"user_id": "user_id", "name": "full_name", "email": "email",
            "role": "role", "created": "created_at"}

@app.route("/")
def index():
    q = request.args.get("q", "").strip()
    column = SORTABLE.get(request.args.get("sort", "user_id"), "user_id")
    users = run(f"SELECT * FROM users WHERE full_name LIKE %s OR email LIKE %s "
                f"ORDER BY {column}", (f"%{q}%", f"%{q}%"), fetch=True)
    return render_template("index.html", users=users, q=q, sort=request.args.get("sort", "user_id"))
```

- The f-string is safe here **only** because `column` is looked up in our dictionary; unknown input falls back to `user_id`.
- **Try it:** `?sort=email;DROP TABLE users` falls back silently.
- **Ask:** "What would you add for 10 million rows?" (`LIMIT/OFFSET` or keyset pagination, indexes. Homework item.)
- Template note: Jinja auto-escapes output, which stops XSS (a different attack).

## 6. CREATE and constraint errors (40-46)

```python
data, errors = read_form(request.form)          # validate first
if not errors:
    try:
        run("INSERT INTO users (full_name, email, role, is_active) "
            "VALUES (%(full_name)s, %(email)s, %(role)s, %(is_active)s)",
            data, commit=True)
        flash("User added.", "ok")
        return redirect(url_for("index"))       # Post/Redirect/Get
    except Error as e:
        errors.append(db_error_message(e))
```

```python
def db_error_message(e):
    if e.errno == errorcode.ER_DUP_ENTRY:
        return "That email is already registered."
    app.logger.exception("Database error")      # details to the log only
    return "A database error occurred. Please try again."
```

**Demo (browser + MySQL shell side by side):**

1. Add "Linus Torvalds", `linus@example.edu`; run `SELECT * FROM users;` to confirm.
2. Add the same email again: the `UNIQUE` violation becomes a friendly message.
3. **Ask:** "Why validate in Python if MySQL already enforces it?" (Better messages and fewer round trips; the DB remains the authority.)
4. Explain **Post/Redirect/Get**: redirect after a successful POST so a refresh does not resubmit.

## 7. UPDATE (46-51)

```python
run("UPDATE users SET full_name=%(full_name)s, email=%(email)s, "
    "role=%(role)s, is_active=%(is_active)s WHERE user_id=%(user_id)s",
    data, commit=True)
```

- Named placeholders (`%(name)s`) with a dict read cleanly for many columns.
- **Never forget `WHERE`.** Show what would happen without it (do not run it; or run it in a transaction and roll back).
- The route first `SELECT`s the row and returns 404 if missing.
- **Demo:** edit a user, then `SELECT full_name, updated_at FROM users;` and watch `updated_at` change with no app code.

## 8. DELETE and CSRF (51-56)

```python
@app.route("/users/<int:user_id>/delete", methods=["POST"])
def delete(user_id):
    removed = run("DELETE FROM users WHERE user_id = %s", (user_id,), commit=True)
    flash("User removed." if removed else "User not found.", "ok" if removed else "error")
    return redirect(url_for("index"))
```

- **POST only.** A GET must never change data: crawlers, prefetchers, and a stray `<img src=".../delete">` would delete rows.
- `cur.rowcount` tells us whether anything was deleted.
- **CSRF:** a hidden token tied to the session is checked before every POST.

```python
@app.before_request
def verify_csrf():
    if request.method == "POST":
        if not secrets.compare_digest(request.form.get("_csrf", ""), session.get("_csrf", "")):
            abort(400, "Invalid CSRF token")
```

**Demo:** in browser dev tools, change the hidden `_csrf` value and submit: `400`. **Design discussion:** hard vs. soft delete (`deleted_at`), foreign keys and `ON DELETE` behavior (exercise).

*Stretch break (56-58).*

## 9. REPORT: aggregation and CSV (58-64)

```python
totals  = run("SELECT COUNT(*) AS total, COALESCE(SUM(is_active),0) AS active FROM users", fetch=True)[0]
by_role = run("SELECT role, COUNT(*) AS total, SUM(is_active) AS active "
              "FROM users GROUP BY role ORDER BY total DESC", fetch=True)
recent  = run("SELECT full_name, email, role, created_at FROM users "
              "ORDER BY created_at DESC, user_id DESC LIMIT 5", fetch=True)
```

- Push the work to the database: `GROUP BY`, `COUNT`, `SUM`, `LIMIT` beat looping in Python.
- `COALESCE` handles the empty-table case (`SUM` of nothing is `NULL`).
- Connect to course content: run `EXPLAIN` on the `GROUP BY role` query and discuss `idx_users_role`.
- `/report.csv` streams the result as a download; discuss how this scales (generators, chunking) for large tables.

## 10. Transactions and pitfalls (64-70)

**Why transactions:** several statements that must succeed or fail together (Atomicity).

```python
conn = pool.get_connection()
try:
    conn.start_transaction()
    cur = conn.cursor()
    cur.execute("UPDATE users SET is_active = 0 WHERE role = %s", (role,))
    cur.execute("INSERT INTO audit_log (action, detail) VALUES (%s, %s)",
                ("deactivate_role", role))
    conn.commit()          # both happen...
except Error:
    conn.rollback()        # ...or neither does
    raise
finally:
    conn.close()
```

(Requires an `audit_log` table and grants; used in the exercise extension.)

| Pitfall | Consequence | Fix |
| --- | --- | --- |
| Credentials in source or Git | Leaks | `.env`, secrets manager |
| Connection never released | Pool exhausted, "Too many connections" | `finally: conn.close()` |
| String-built SQL | Injection | Placeholders plus whitelists |
| Connecting as root | Total compromise | Least privilege |
| Raw DB errors shown to users | Information leak | Log details, generic message |
| Forgetting `commit()` | Silently lost writes | Commit explicitly |
| `UPDATE`/`DELETE` without `WHERE` | Whole-table change | Review, test in a transaction |
| N+1 queries, no `LIMIT` | Slow pages | JOIN, pagination, indexes |

**Production notes (one minute):** TLS to the database, a production WSGI server, authentication on the app itself, and ORMs (SQLAlchemy), which still send parameterized SQL underneath.

## 11. Pair exercise (70-77)

**Task:** extend the app with departments.

1. `CREATE TABLE departments (dept_id INT AUTO_INCREMENT PRIMARY KEY, name VARCHAR(80) NOT NULL UNIQUE);`
2. `ALTER TABLE users ADD COLUMN dept_id INT NULL, ADD FOREIGN KEY (dept_id) REFERENCES departments(dept_id) ON DELETE SET NULL;`
3. Add a department dropdown to the form and show it in the user list (`LEFT JOIN`).
4. Add a "users per department" block to the report (`GROUP BY`).
5. *(Extension)* Deactivate all users in a department inside one transaction.

**Checkpoint questions:** Which new privileges does `webapp` need? What happens to users when a department is deleted? Why `LEFT JOIN` rather than `JOIN`?

## 12. Recap and exit ticket (77-80)

**Recap:** least-privilege user, then env-var credentials, then pooled connections, then parameterized queries (+ whitelist for identifiers), then constraints for integrity, then transactions, then handle and log errors.

**Exit ticket (written, 1-2 sentences each):**

1. Why can't a placeholder be used for a column name in `ORDER BY`?
2. What happens under load if `conn.close()` is never called?
3. Name one defense against SQL injection besides parameterization.
4. Why must delete be a POST request?

**Answer key**

1. Placeholders bind values after the statement is parsed; identifiers are part of its structure, so whitelist allowed names.
2. Connections are never returned, the pool empties, later requests block or fail, and the server can hit `max_connections`.
3. Least-privilege accounts, input allowlisting, parameterized stored procedures or an ORM, hiding raw errors, monitoring.
4. GET requests must be safe and repeatable (crawlers, prefetching, links); state changes belong in POST, protected by a CSRF token.

## Homework (due next class)

1. Add pagination (`LIMIT/OFFSET`, page links) to the user list.
2. Run `EXPLAIN` on the search query before and after adding an index; submit both outputs and a 3-sentence interpretation.
3. Replace hard delete with soft delete (`deleted_at`) and update every query accordingly.
4. Write a half-page reflection on one security decision you made and the attack it prevents.

**Suggested rubric (20 pts):** correctness 8, parameterized queries and error handling 6, schema and indexing choices 4, reflection 2.

## Instructor notes

- **If behind:** shorten Section 3 (show only `run()`), assign Section 10 as a handout, and skip CSV.
- **If ahead:** show soft delete live, or compare with SQLAlchemy.
- **Common student issues:** *Access denied* (password mismatch between `.env` and `schema.sql`); *Can't connect* (service not running, wrong port); *Too many connections* (leaked connection in a modified route); `ModuleNotFoundError` (virtual environment not active).
- **Docker alternative:** `docker run -e MYSQL_ROOT_PASSWORD=... -p 3306:3306 mysql:8`, then point `DB_HOST=127.0.0.1`.
- **Assessment tie-in:** pair this lecture with a lab where students attack and then fix a deliberately vulnerable route.