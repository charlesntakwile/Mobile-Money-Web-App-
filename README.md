# Mobile Money Web App (Flask + database(wamp))

. The web pages (front end) and Flask code (back end) sit on top of the `momodb` database. Money movement, PIN checks, fees and lockouts all happen inside the stored procedures, so the database enforces the rules, not the web code.

## What it does
- Log in with phone number and PIN (3 wrong PINs block the wallet)
- Dashboard with balance and mini statement
- Send money (PIN required, tiered fee goes to the company wallet)
- Agent cash-in (only agent wallets see this form)
- Admin page: total money check, fees collected, wallets with Unblock, suspicious activity, daily volume, recent transactions

## Folder layout
```
momo-app/
  app.py                 back end: routes and database calls
  schema_additions.sql   views, login/unblock procedures, limited DB user
  requirements.txt
  templates/             front end pages (base, login, dashboard, admin)
```

## Setup 
1. Make sure `momodb` exists with its tables.
2. Run `schema_additions.sql` once (as root): `sudo mysql < schema_additions.sql` or paste it into DBeaver. Change the `momo_app` password inside it if you like.
3. Install Python 3.10+ and the packages:
   ```
   python -m venv venv
   venv\Scripts\activate          (Windows)   |   source venv/bin/activate   (Linux/macOS)
   pip install -r requirements.txt
   ```
4. Optional settings (defaults work for the lab): `DB_HOST`, `DB_PORT` (3307 if you use WAMP's MariaDB), `DB_USER`, `DB_PASSWORD`, `DB_NAME`, `SECRET_KEY`, `ADMIN_PASSWORD`.
5. Run: `python app.py` then open http://localhost:5000


## Test accounts (PIN 1234 for all)
| Phone | Who |
|---|---|
| 0999000001 | Agent Lilongwe 01 (can cash in) |
| 0888111111 | Tadala Chirwa (customer) |
| 0888222222 | Madalitso Kumwenda (customer) |
| 0999555555 | City Supermarket (merchant) |

Admin page: /admin, password `admin123` (change it with ADMIN_PASSWORD).

## Test script (take screenshots)
1. Log in as the agent, cash in 30,000 to 0888111111.
2. Log in as Tadala, send 15,000 to 0888222222 (fee 300 appears in the statement and in Admin fees).
3. Send with a wrong PIN three times, then try to log in: the wallet is blocked. Unblock it in /admin.
4. Try to send more than the balance: you get "Insufficient balance".
5. In /admin check the total money is unchanged (5,070,000.00).

