"""Zero Library: Flask + MySQL library website."""
import csv
import io
import os
import re
import secrets

from dotenv import load_dotenv
from flask import (Flask, Response, abort, flash, redirect, render_template,
                   request, session, url_for)
from mysql.connector import Error, errorcode, pooling

load_dotenv()

app = Flask(__name__)
app.secret_key = os.environ.get("SECRET_KEY", "dev-only-change-me")

# One pool for the whole app: connections are expensive, so reuse them.
pool = pooling.MySQLConnectionPool(
    pool_name="webpool",
    pool_size=5,
    host=os.environ.get("DB_HOST", "localhost"),
    port=int(os.environ.get("DB_PORT", 3306)),
    user=os.environ["DB_USER"],
    password=os.environ["DB_PASSWORD"],
    database=os.environ["DB_NAME"],
    use_pure=True,
)

# Identifiers cannot be parameterized, so we whitelist sortable columns.
SORTABLE = {"title": "title", "author": "author_name",
            "genre": "genre", "id": "item_id"}


# ---------- database helper ----------
def run(sql, params=(), *, fetch=False, commit=False, new_id=False):
    """Run ONE parameterized statement and always give the connection back."""
    conn = pool.get_connection()
    cur = None
    try:
        cur = conn.cursor(dictionary=True)
        cur.execute(sql, params)
        if commit:
            conn.commit()
        return cur.lastrowid if new_id else (cur.fetchall() if fetch else cur.rowcount)
    except Error:
        conn.rollback()
        raise
    finally:
        if cur:
            cur.close()
        conn.close()  # returns the connection to the pool


# ---------- CSRF protection (state-changing requests only) ----------
def csrf_token():
    if "_csrf" not in session:
        session["_csrf"] = secrets.token_hex(16)
    return session["_csrf"]


app.jinja_env.globals["csrf_token"] = csrf_token


@app.before_request
def verify_csrf():
    if request.method == "POST":
        sent = request.form.get("_csrf", "")
        if not secrets.compare_digest(sent, session["_csrf"]):
            abort(400, "Invalid CSRF token")



# ---------- validation ----------
def read_form(form, user_id=None):
    data = {
        "id": user_id,
        "first_name": form.get("first_name", "").strip(),
        "last_name": form.get("last_name", "").strip(),
        "email": form.get("email", "").strip().lower(),
    }
    errors = []
    if not data["first_name"] or len(data["first_name"]) > 45:
        errors.append("First name is required (max 45 characters).")
    if not data["last_name"] or len(data["last_name"]) > 45:
        errors.append("Last name is required (max 45 characters).")
    if len(data["email"]) > 250 or not re.fullmatch(r"[^\s@]+@[^\s@]+\.[^\s@]+", data["email"]):
        errors.append("A valid email address is required.")
    return data, errors

# ---------- database errors ----------
def db_error_message(e):
    if e.errno == errorcode.ER_DUP_ENTRY:
        return "That item is already checked out."
    if e.errno == errorcode.ER_ROW_IS_REFERENCED_2:
        return "This member has existing checkout records."
    app.logger.exception("Database error")
    return "A database error occurred. Please try again."

@app.errorhandler(Error)
def handle_db_error(e):
    return render_template("error.html", message=db_error_message(e)), 500


# ---------- READ: catalog + search + sort ----------
@app.route("/")
def index():
    q = request.args.get("q", "").strip()
    media = request.args.get("media", "all")
    available = request.args.get("available", "")
    sort = request.args.get("sort", "title")
    column = SORTABLE.get(sort, "title")
    # An item is checked out if it has no return date.
    items = run("""SELECT v.*, CASE WHEN EXISTS (
        SELECT 1 FROM checkouts c WHERE c.return_date IS NULL AND
        ((v.media_type = 'Book' AND c.book_id = v.item_id) OR
         (v.media_type = 'CD' AND c.cd_id = v.item_id))
        ) THEN 0 ELSE 1 END AS available
        FROM v_library_catalog v
        WHERE (v.title LIKE %s OR v.author_name LIKE %s OR v.genre LIKE %s)
          AND (%s = 'all' OR v.media_type = %s)
        HAVING (%s <> '1' OR available = 1)
        ORDER BY """ + column, (f"%{q}%", f"%{q}%", f"%{q}%", media, media, available), fetch=True)
    return render_template("index.html", items=items, q=q, media=media, available=available, sort=sort)

# ---------- READ: member account ----------
@app.route("/users")
def users():
    member_id = session.get("member_id")
    rows = run("SELECT * FROM users WHERE id=%s", (member_id,), fetch=True)
    return render_template("users.html", user=rows[0] if rows else None)


# ---------- email-based demo member selection ----------
@app.route("/users/select", methods=["POST"])
def select_user():
    email = request.form.get("email", "").strip().lower()
    rows = run("SELECT id FROM users WHERE email=%s", (email,), fetch=True)
    if rows:
        session["member_id"] = rows[0]["id"]
        flash("Member signed in.", "ok")
    else:
        flash("Member not found.", "error")
    return redirect(url_for("users"))


@app.route("/users/signout", methods=["POST"])
def signout():
    session.pop("member_id", None)
    return redirect(url_for("users"))


# ---------- CREATE: member ----------
@app.route("/users/new", methods=["GET", "POST"])
def create():
    if request.method == "POST":
        data, errors = read_form(request.form)
        if not errors:
            try:
                member_id = run("INSERT INTO users (first_name, last_name, email) "
                    "VALUES (%(first_name)s, %(last_name)s, %(email)s)", data, commit=True, new_id=True)
                session["member_id"] = member_id
                flash("Member added.", "ok")
                return redirect(url_for("users"))
            except Error as e:
                errors.append("That email address is already registered." if e.errno == errorcode.ER_DUP_ENTRY else db_error_message(e))
        for err in errors:
            flash(err, "error")
        return render_template("form.html", user=data, mode="Add")
    return render_template("form.html", user={}, mode="Add")


# ---------- UPDATE: member ----------
@app.route("/users/<int:user_id>/edit", methods=["GET", "POST"])
def edit(user_id):
    if session.get("member_id") != user_id:
        abort(403)
    rows = run("SELECT * FROM users WHERE id=%s", (user_id,), fetch=True)
    if not rows:
        abort(404)
    if request.method == "POST":
        data, errors = read_form(request.form, user_id)
        if not errors:
            try:
                run("UPDATE users SET first_name=%(first_name)s, "
                    "last_name=%(last_name)s, email=%(email)s WHERE id=%(id)s", data, commit=True)
                flash("Member updated.", "ok")
                return redirect(url_for("users"))
            except Error as e:
                errors.append("That email address is already registered." if e.errno == errorcode.ER_DUP_ENTRY else db_error_message(e))
        for err in errors:
            flash(err, "error")
        return render_template("form.html", user=data, mode="Edit")
    return render_template("form.html", user=rows[0], mode="Edit")


# ---------- DELETE: member (POST only) ----------
@app.route("/users/<int:user_id>/delete", methods=["POST"])
def delete(user_id):
    if session.get("member_id") != user_id:
        abort(403)
    try:
        removed = run("DELETE FROM users WHERE id=%s", (user_id,), commit=True)
        session.pop("member_id", None)
        flash("Member removed." if removed else "Member not found.", "ok" if removed else "error")
    except Error as e:
        flash(db_error_message(e), "error")
    return redirect(url_for("users"))


# ---------- CREATE: checkout ----------
@app.route("/checkouts/new", methods=["POST"])
def create_checkout():
    member_id = session.get("member_id")
    if not member_id:
        flash("Select a registered member first.", "error")
        return redirect(url_for("users"))
    media = request.form.get("media_type")
    item_id = request.form.get("item_id", type=int)
    if media not in ("Book", "CD") or item_id is None or item_id <= 0:
        abort(400)
    book_id = item_id if media == "Book" else None
    cd_id = item_id if media == "CD" else None
    try:
        # The unique indexes prevent double checkouts.
        run("INSERT INTO checkouts (checkout_date, book_id, cd_id, users_id) "
            "VALUES (CURRENT_DATE(), %s, %s, %s)",
            (book_id, cd_id, member_id), commit=True)
        flash("Item checked out.", "ok")
    except Error as e:
        flash(db_error_message(e), "error")

    return redirect(url_for("checkouts"))

# ---------- READ: checkout history ----------
@app.route("/checkouts")
def checkouts():
    if not session.get("member_id"):
        flash("Select a demo member first.", "error")
        return redirect(url_for("users"))
    rows = run("""SELECT c.id, COALESCE(b.title,d.title) AS title,
        CASE WHEN c.book_id IS NOT NULL THEN 'Book' ELSE 'CD' END AS media_type,
        c.checkout_date, c.return_date,
        fn_get_checkout_status(c.id) AS status
        FROM checkouts c LEFT JOIN book b ON c.book_id=b.id
        LEFT JOIN cd d ON c.cd_id=d.id
        WHERE c.users_id=%s ORDER BY c.checkout_date DESC,c.id DESC""",
        (session["member_id"],), fetch=True)
    return render_template("checkouts.html", rows=rows)

# ---------- UPDATE: checkout (return item) ----------
@app.route("/checkouts/<int:checkout_id>/return", methods=["POST"])
def edit_checkout(checkout_id):
    if not session.get("member_id"):
        abort(403)
    try:
        updated = run("UPDATE checkouts SET return_date=CURRENT_DATE() "
                      "WHERE id=%s AND users_id=%s AND return_date IS NULL",
                      (checkout_id, session["member_id"]), commit=True)
        flash("Item returned." if updated else "Active checkout not found.", "ok" if updated else "error")
    except Error as e:
        flash(db_error_message(e), "error")
    return redirect(url_for("checkouts"))


# ---------- DELETE: checkout (POST only) ----------
@app.route("/checkouts/<int:checkout_id>/delete", methods=["POST"])
def delete_checkout(checkout_id):
    if not session.get("member_id"):
        abort(403)
    try:
        removed = run("DELETE FROM checkouts WHERE id=%s AND users_id=%s "
                      "AND return_date IS NULL", (checkout_id, session["member_id"]), commit=True)
        flash("Checkout canceled." if removed else "Active checkout not found.", "ok" if removed else "error")
    except Error as e:
        flash(db_error_message(e), "error")
    return redirect(url_for("checkouts"))


# ---------- REPORT ----------

# Created so we don't need to rewrite twice for report() and report_csv()
REPORT_SQL = """SELECT CASE WHEN c.book_id IS NOT NULL THEN 'Book' ELSE 'CD' END AS media_type,
    COALESCE(b.genre,d.genre,'Unknown') AS genre,
    COUNT(*) AS checkout_count,
    SUM(c.return_date IS NULL) AS active
    FROM checkouts c LEFT JOIN book b ON c.book_id=b.id
    LEFT JOIN cd d ON c.cd_id=d.id
    GROUP BY media_type, genre ORDER BY checkout_count DESC, media_type, genre"""

@app.route("/report")
def report():
    totals = run("SELECT COUNT(*) AS total, COALESCE(SUM(return_date IS NULL),0) AS active FROM checkouts", fetch=True)[0]
    return render_template("report.html", totals=totals, sql_report_data=run(REPORT_SQL, fetch=True))

@app.route("/report.csv")
def report_csv():
    rows = run(REPORT_SQL, fetch=True)
    buf = io.StringIO()
    writer = csv.writer(buf)
    writer.writerow(["media_type", "genre", "checkout_count", "active"])
    for r in rows:
        writer.writerow([r[k] for k in ("media_type", "genre", "checkout_count", "active")])
    return Response(buf.getvalue(), mimetype="text/csv", headers={"Content-Disposition": "attachment; filename=checkouts.csv"})

# ---------- connection check (handy in class) ----------
@app.route("/health")
def health():
    try:
        run("SELECT 1", fetch=True)
        return {"database": "ok"}
    except Error:
        return {"database": "unreachable"}, 503


if __name__ == "__main__":
    app.run(debug=False)
