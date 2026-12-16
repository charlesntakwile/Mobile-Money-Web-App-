"""Mobile Money web app: Flask front end and back end on top of the momodb database.
All money movement is done by the stored procedures from Project 10, so the
database enforces PINs, fees, lockouts and atomic transfers, not the web code."""
import os
from decimal import Decimal, InvalidOperation
from functools import wraps

import mysql.connector
from flask import Flask, flash, redirect, render_template, request, session, url_for

app = Flask(__name__)
app.secret_key = os.environ.get("SECRET_KEY", "change-this-secret-before-real-use")
ADMIN_PASSWORD = os.environ.get("ADMIN_PASSWORD", "admin123")
DB = dict(
    host=os.environ.get("DB_HOST", "localhost"),
    port=int(os.environ.get("DB_PORT", "3306")),
    user=os.environ.get("DB_USER", "momo_app"),
    password=os.environ.get("DB_PASSWORD", "MomoApp#2026"),
    database=os.environ.get("DB_NAME", "momodb"),
)


def connect():
    # autocommit is required: the procedures manage their own transactions, and a
    # wrong-PIN counter must be saved even though the call raises an error.
    return mysql.connector.connect(autocommit=True, **DB)


def query(sql, params=()):
    conn = connect()
    try:
        cur = conn.cursor(dictionary=True)
        cur.execute(sql, params)
        return cur.fetchall()
    finally:
        conn.close()


def call(proc, args):
    """Call a stored procedure. Returns its result rows (if any) or raises
    mysql.connector.Error whose .msg is the procedure's MESSAGE_TEXT."""
    conn = connect()
    try:
        cur = conn.cursor()
        cur.callproc(proc, args)
        return [row for res in cur.stored_results() for row in res.fetchall()]
    finally:
        conn.close()


def login_required(view):
    @wraps(view)
    def wrapper(*a, **kw):
        if "phone" not in session:
            return redirect(url_for("login"))
        return view(*a, **kw)
    return wrapper


def money(value):
    try:
        amount = Decimal(value)
    except (InvalidOperation, TypeError):
        return None
    return amount if amount > 0 else None


@app.errorhandler(mysql.connector.Error)
def db_error(err):
    flash("Database error: " + str(err.msg), "err")
    return redirect(request.referrer or url_for("login"))


@app.route("/login", methods=["GET", "POST"])
def login():
    if request.method == "POST":
        phone = request.form.get("phone", "").strip()
        pin = request.form.get("pin", "").strip()
        try:
            rows = call("sp_login", (phone, pin))
        except mysql.connector.Error as err:
            flash(err.msg, "err")
            return render_template("login.html")
        wallet_id, name, wtype, phone = rows[0]
        session.clear()
        session.update(phone=phone, name=name, wtype=wtype)
        return redirect(url_for("dashboard"))
    return render_template("login.html")


@app.route("/logout")
def logout():
    session.clear()
    return redirect(url_for("login"))


@app.route("/")
@login_required
def dashboard():
    me = query("SELECT * FROM v_wallets WHERE phone = %s", (session["phone"],))[0]
    txns = query(
        "SELECT * FROM v_txn_detail WHERE from_phone = %s OR to_phone = %s "
        "ORDER BY txn_id DESC LIMIT 15", (session["phone"], session["phone"]))
    return render_template("dashboard.html", me=me, txns=txns)


@app.post("/send")
@login_required
def send():
    amount = money(request.form.get("amount"))
    if amount is None:
        flash("Enter a valid amount.", "err")
        return redirect(url_for("dashboard"))
    to = request.form.get("to", "").strip()
    call("sp_send", (session["phone"], to, amount, request.form.get("pin", "")))
    flash("Sent MWK %s to %s." % (f"{amount:,.2f}", to), "ok")
    return redirect(url_for("dashboard"))


@app.post("/cashin")
@login_required
def cashin():
    if session.get("wtype") != "AGENT":
        flash("Only agents can do cash-in.", "err")
        return redirect(url_for("dashboard"))
    amount = money(request.form.get("amount"))
    if amount is None:
        flash("Enter a valid amount.", "err")
        return redirect(url_for("dashboard"))
    customer = request.form.get("customer", "").strip()
    call("sp_cash_in", (session["phone"], customer, amount))
    flash("Cash-in of MWK %s to %s done." % (f"{amount:,.2f}", customer), "ok")
    return redirect(url_for("dashboard"))


@app.route("/admin", methods=["GET", "POST"])
def admin():
    if request.method == "POST" and "password" in request.form:
        if request.form["password"] == ADMIN_PASSWORD:
            session["admin"] = True
        else:
            flash("Wrong admin password.", "err")
        return redirect(url_for("admin"))
    if not session.get("admin"):
        return render_template("admin.html", authed=False)
    data = dict(
        authed=True,
        total=query("SELECT SUM(balance) AS v FROM v_wallets")[0]["v"],
        fees=query("SELECT balance AS v FROM v_wallets WHERE wallet_type = 'COMPANY'")[0]["v"],
        wallets=query("SELECT * FROM v_wallets ORDER BY wallet_type, owner_name"),
        daily=query("SELECT DATE(created_at) AS day, txn_type, COUNT(*) AS n, "
                    "SUM(amount) AS volume, SUM(fee) AS fees FROM v_txn_detail "
                    "GROUP BY DATE(created_at), txn_type ORDER BY day DESC"),
        suspicious=query("SELECT from_phone, from_name, COUNT(*) AS n, SUM(amount) AS total "
                         "FROM v_txn_detail WHERE txn_type = 'SEND' "
                         "AND created_at >= NOW() - INTERVAL 10 MINUTE "
                         "GROUP BY from_phone, from_name HAVING n >= 5 OR total > 1000000"),
        recent=query("SELECT * FROM v_txn_detail ORDER BY txn_id DESC LIMIT 20"),
    )
    return render_template("admin.html", **data)


@app.post("/admin/unblock")
def unblock():
    if not session.get("admin"):
        return redirect(url_for("admin"))
    call("sp_unblock", (request.form.get("phone", ""),))
    flash("Wallet unblocked.", "ok")
    return redirect(url_for("admin"))


@app.route("/admin/logout")
def admin_logout():
    session.pop("admin", None)
    return redirect(url_for("login"))


if __name__ == "__main__":
    # host 0.0.0.0 lets a phone on the same Wi-Fi open http://<laptop-ip>:5000
    app.run(host="0.0.0.0", port=5000, debug=True)
