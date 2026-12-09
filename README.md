# Zero Library: Flask + MySQL CRUD Demo

A small web application for a database systems course. It can **add**, **update**,
and **remove** users and checkouts, list books and CDs with search, sort and availability filters,
and show a **report** (totals, checkouts by media type and genre, CSV export).

## Quick start

Run `schema.sql` on a fresh database. If a `library` database already exists, run the following in MySQL Workbench before running `schema.sql`:

```sql
DROP DATABASE IF EXISTS library;
```

Alternatively, run the following commands from a terminal in the project directory without opening MySQL Workbench.

```bash
mysql -u root -p -e "DROP DATABASE IF EXISTS library;"
mysql -u root -p < schema.sql
mysql -u root -p library < seed.sql
```

Open and execute schema.sql, followed by seed.sql.

If needed, make sure the webapp account has the correct password by executing:

```sql
ALTER USER 'webapp'@'localhost'
IDENTIFIED BY 'ChangeMe!123';
```

```bash
# 2. Python environment
python -m venv venv
source venv/bin/activate          # Windows: venv\Scripts\activate
pip install -r requirements.txt

# 3. Configuration (credentials stay out of source code)
cp .env.example .env              # edit values if you changed the password

# 4. Run
python app.py                     # open http://127.0.0.1:5000
```

Check the connection at `http://127.0.0.1:5000/health`.

## Where each concept lives (`app.py`)


| Concept                           | Location                                       |
| --------------------------------- | ---------------------------------------------- |
| Connection pooling                | `pooling.MySQLConnectionPool(...)`             |
| Safe execute / release / rollback | `run()`                                        |
| Parameterized queries             | every`run(...)` call; values passed separately |
| Identifier whitelist (ORDER BY)   | `SORTABLE` and `index()`                       |
| CREATE / READ / UPDATE / DELETE   | `create()`, `users()`, `edit()`, `delete()` (users); `create_checkout()`, `checkouts()`, `edit_checkout()`, `delete_checkout()` (checkouts) |
| Aggregation report                | `report()` (`COUNT`, `SUM`, `GROUP BY`)        |
| Constraint to friendly error      | `db_error_message()` (duplicate checkout, foreign key)         |
| CSRF and POST-only deletes        | `verify_csrf()`, `delete()`, `delete_checkout()` |

## Troubleshooting

- *Access denied*: password in `.env` must match the MySQL `webapp` account password.
- *Can't connect*: is MySQL running, and are host and port correct?
- *Too many connections*: a code path forgot to release its connection.
- *Windows access violation*: keep `use_pure=True` in `pooling.MySQLConnectionPool(...)`.

## Demo pages

- Home page: `/`
- My Account: `/users`
- Add user: `/users/new`
- My Checkouts: `/checkouts`
- Report: `/report`


