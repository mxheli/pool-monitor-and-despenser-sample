"""
====================================================
  POOL MONITOR - MOCK DATA POPULATION SCRIPT
====================================================
  Run this script ONCE to fill your database with
  realistic demo data for your lecturer presentation.

  HOW TO RUN:
  1. Open your terminal / command prompt
  2. Navigate to your server folder:
       cd path/to/your/server
  3. Run:
       python populate_mock_data.py
====================================================
"""

import sqlite3
import os
import random
from datetime import datetime, timedelta
from werkzeug.security import generate_password_hash

# ── Find the database ──────────────────────────────────────────────────────────
DB_PATH = os.path.join(os.path.dirname(__file__), 'instance', 'pool_monitor.db')

print("=" * 52)
print("  POOL MONITOR - MOCK DATA SCRIPT")
print("=" * 52)
print(f"\n📂 Database path: {DB_PATH}")

if not os.path.exists(DB_PATH):
    print("\n❌  Database file not found!")
    print("    Make sure you have started the server at least once.")
    print(f"    Expected location: {DB_PATH}")
    exit(1)

conn = sqlite3.connect(DB_PATH)
conn.row_factory = sqlite3.Row
cur = conn.cursor()

print("\n✅  Connected to database successfully!\n")

# ── Helper ─────────────────────────────────────────────────────────────────────
def ts(days_ago=0, hours_ago=0, minutes_ago=0):
    """Return an ISO timestamp offset from now."""
    dt = datetime.utcnow() - timedelta(days=days_ago, hours=hours_ago, minutes=minutes_ago)
    return dt.strftime('%Y-%m-%d %H:%M:%S')

def rand_ph():
    """Realistic pool pH: mostly normal, occasional drift."""
    return round(random.uniform(7.0, 7.8), 2)

def rand_turbidity():
    """Pool turbidity in NTU: mostly clear, occasional spike."""
    return round(random.uniform(0.5, 12.0), 2)

def rand_temp():
    """Pool temperature in °C: typical outdoor pool."""
    return round(random.uniform(26.0, 31.0), 2)

def rand_rssi():
    """WiFi signal strength (negative dBm)."""
    return random.randint(-75, -45)

def water_quality(ph, turbidity, temp):
    if ph < 7.0 or ph > 7.8 or turbidity > 20 or temp > 32:
        return 'critical'
    elif ph < 7.2 or ph > 7.6 or turbidity > 10 or temp > 30:
        return 'acceptable'
    else:
        return 'optimal'

# ══════════════════════════════════════════════════════════════════════════════
#  1. USERS
# ══════════════════════════════════════════════════════════════════════════════
print("👤  Creating users ...")

users = [
    {
        'email': 'admin@pool.com',
        'password': 'Admin@123',
        'first_name': 'Admin',
        'last_name': 'User',
        'role': 'admin',
    },
    {
        'email': 'tech@pool.com',
        'password': 'Tech@123',
        'first_name': 'Sara',
        'last_name': 'Tech',
        'role': 'technician',
    },
    {
        'email': 'viewer@pool.com',
        'password': 'View@123',
        'first_name': 'Mark',
        'last_name': 'Viewer',
        'role': 'viewer',
    },
]

for u in users:
    cur.execute("SELECT id FROM user_accounts WHERE email = ?", (u['email'],))
    if cur.fetchone():
        print(f"   ⚠️  User {u['email']} already exists — skipping")
        continue
    cur.execute(
        """INSERT INTO user_accounts
           (email, password_hash, first_name, last_name, role, is_active, created_at, last_login)
           VALUES (?, ?, ?, ?, ?, 1, ?, ?)""",
        (
            u['email'],
            generate_password_hash(u['password']),
            u['first_name'],
            u['last_name'],
            u['role'],
            ts(days_ago=30),
            ts(hours_ago=2),
        ),
    )
    print(f"   ✅  Created user: {u['email']}  |  password: {u['password']}  |  role: {u['role']}")

# ══════════════════════════════════════════════════════════════════════════════
#  2. DEVICE
# ══════════════════════════════════════════════════════════════════════════════
print("\n🖥️   Creating pool device ...")

DEVICE_ID = 'POOL-MONITOR-001'

cur.execute("SELECT id FROM pool_devices WHERE device_id = ?", (DEVICE_ID,))
if cur.fetchone():
    print(f"   ⚠️  Device {DEVICE_ID} already exists — skipping")
else:
    cur.execute(
        """INSERT INTO pool_devices (device_id, name, location, registered_at, last_seen)
           VALUES (?, ?, ?, ?, ?)""",
        (DEVICE_ID, 'Main Pool Monitor', 'Outdoor Pool - Building A', ts(days_ago=30), ts()),
    )
    print(f"   ✅  Created device: {DEVICE_ID}")

# ══════════════════════════════════════════════════════════════════════════════
#  3. DEVICE CONFIG
# ══════════════════════════════════════════════════════════════════════════════
print("\n⚙️   Setting device configuration ...")

cur.execute("SELECT id FROM pool_device_configs WHERE device_id = ?", (DEVICE_ID,))
if cur.fetchone():
    print("   ⚠️  Config already exists — skipping")
else:
    cur.execute(
        """INSERT INTO pool_device_configs
           (device_id, updated_at,
            ph_offset, ph_slope, turbidity_offset, turbidity_slope, temp_offset,
            ph_optimal, ph_acceptable, ph_critical,
            turbidity_optimal, turbidity_acceptable, turbidity_critical,
            temp_optimal, temp_acceptable, temp_critical,
            post_interval, config_interval)
           VALUES (?, ?, 0.0, 1.0, 0.0, 1.0, 0.0,
                   7.4, 7.8, 8.5,
                   5.0, 20.0, 50.0,
                   26.0, 30.0, 33.0,
                   1000, 60000)""",
        (DEVICE_ID, ts()),
    )
    print("   ✅  Device config created")

# ══════════════════════════════════════════════════════════════════════════════
#  4. SENSOR READINGS  (7 days × 24 hours × 2 readings = ~336 rows)
# ══════════════════════════════════════════════════════════════════════════════
print("\n📊  Inserting 7 days of sensor readings (~336 rows) ...")

cur.execute("SELECT COUNT(*) FROM pool_sensor_readings WHERE device_id = ?", (DEVICE_ID,))
existing = cur.fetchone()[0]

if existing > 100:
    print(f"   ⚠️  {existing} readings already exist — skipping")
else:
    readings_inserted = 0
    uptime_seconds = 0

    for day in range(7, 0, -1):          # 7 days ago → today
        for hour in range(0, 24):        # every hour
            for half in [0, 30]:         # on the hour and half-hour
                ph          = rand_ph()
                turbidity   = rand_turbidity()
                temperature = rand_temp()
                quality     = water_quality(ph, turbidity, temperature)
                uptime_seconds += 1800   # +30 min

                cur.execute(
                    """INSERT INTO pool_sensor_readings
                       (device_id, timestamp, ph, turbidity, temperature,
                        water_quality, wifi_rssi, uptime)
                       VALUES (?, ?, ?, ?, ?, ?, ?, ?)""",
                    (
                        DEVICE_ID,
                        ts(days_ago=day, hours_ago=hour, minutes_ago=half),
                        ph, turbidity, temperature, quality,
                        rand_rssi(), uptime_seconds,
                    ),
                )
                readings_inserted += 1

    print(f"   ✅  {readings_inserted} sensor readings inserted")

# ══════════════════════════════════════════════════════════════════════════════
#  5. ALERTS
# ══════════════════════════════════════════════════════════════════════════════
print("\n🚨  Creating sample alerts ...")

cur.execute("SELECT COUNT(*) FROM pool_alerts WHERE device_id = ?", (DEVICE_ID,))
if cur.fetchone()[0] > 0:
    print("   ⚠️  Alerts already exist — skipping")
else:
    alerts = [
        # (days_ago, type, severity, message, value, acknowledged)
        (6, 'ph_critical',          'critical', 'pH level critically high: 8.7',           8.7,  1),
        (5, 'turbidity_warning',    'warning',  'Turbidity slightly elevated: 18.3 NTU',   18.3, 1),
        (4, 'temp_warning',         'warning',  'Temperature above optimal: 31.2°C',       31.2, 1),
        (3, 'ph_warning',           'warning',  'pH drifting low: 7.1',                    7.1,  1),
        (2, 'turbidity_critical',   'critical', 'Turbidity critical: 52.0 NTU',            52.0, 1),
        (1, 'ph_warning',           'warning',  'pH slightly elevated: 7.9',               7.9,  0),
        (0, 'temp_critical',        'critical', 'Temperature critical: 33.8°C',            33.8, 0),
        (0, 'ph_critical',          'critical', 'pH level critically low: 6.8',            6.8,  0),
    ]

    for a in alerts:
        cur.execute(
            """INSERT INTO pool_alerts
               (device_id, timestamp, alert_type, severity, message, value, acknowledged)
               VALUES (?, ?, ?, ?, ?, ?, ?)""",
            (DEVICE_ID, ts(days_ago=a[0]), a[1], a[2], a[3], a[4], a[5]),
        )

    print(f"   ✅  {len(alerts)} alerts created (5 resolved, 3 active/unacknowledged)")

# ══════════════════════════════════════════════════════════════════════════════
#  6. CHEMICAL DISPENSER JOBS
# ══════════════════════════════════════════════════════════════════════════════
print("\n🧪  Creating chemical dispensing history ...")

cur.execute("SELECT COUNT(*) FROM chemical_dispenser_jobs WHERE device_id = ?", (DEVICE_ID,))
if cur.fetchone()[0] > 0:
    print("   ⚠️  Dispenser jobs already exist — skipping")
else:
    dispenser_jobs = [
        # (days_ago, hcl,  soda, cl,   al,   flag)
        (6,  0.0,  50.0, 30.0, 10.0, 'auto'),
        (5,  20.0, 0.0,  25.0, 5.0,  'auto'),
        (4,  0.0,  30.0, 20.0, 0.0,  'auto'),
        (3,  15.0, 0.0,  35.0, 10.0, 'auto'),
        (2,  0.0,  45.0, 0.0,  15.0, 'manual'),
        (1,  10.0, 0.0,  40.0, 0.0,  'auto'),
        (0,  0.0,  25.0, 30.0, 5.0,  'auto'),
        (0,  5.0,  0.0,  20.0, 0.0,  'manual'),
    ]

    for j in dispenser_jobs:
        cur.execute(
            """INSERT INTO chemical_dispenser_jobs
               (device_id, hcl, soda, cl, al, flag, timestamp)
               VALUES (?, ?, ?, ?, ?, ?, ?)""",
            (DEVICE_ID, j[1], j[2], j[3], j[4], j[5], ts(days_ago=j[0])),
        )

    print(f"   ✅  {len(dispenser_jobs)} dispensing jobs created")

# ── Commit & close ─────────────────────────────────────────────────────────────
conn.commit()
conn.close()

# ══════════════════════════════════════════════════════════════════════════════
print("\n" + "=" * 52)
print("  ✅  ALL MOCK DATA INSERTED SUCCESSFULLY!")
print("=" * 52)
print("""
📋  DEMO LOGIN CREDENTIALS:
┌─────────────────────────────────────────────┐
│  ADMIN     │  admin@pool.com  │  Admin@123  │
│  TECHNICIAN│  tech@pool.com   │  Tech@123   │
│  VIEWER    │  viewer@pool.com │  View@123   │
└─────────────────────────────────────────────┘

📊  DATA SUMMARY:
  • 3 users (admin, technician, viewer)
  • 1 pool monitoring device
  • 7 days of sensor readings (~336 readings)
  • 8 alerts (5 resolved, 3 active)
  • 8 chemical dispensing jobs

🚀  NEXT STEP:
  Start your server:   python main.py
  Then run your app and log in with the credentials above!
""")
