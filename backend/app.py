import json
import logging
import os
import socket
import sys

import psycopg2
from psycopg2.extras import RealDictCursor
import redis
from flask import Flask, jsonify, request

# Configure clean stdout logging so Docker / AWS CloudWatch captures every line
logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
    stream=sys.stdout,
)
logger = logging.getLogger("dispatch-api")

app = Flask(__name__)

DATABASE_URL = os.environ.get("DATABASE_URL")
if not DATABASE_URL:
    logger.error("DATABASE_URL environment variable is not set")

HOSPITALS_CACHE_KEY = "hospitals:beds:all"
HOSPITALS_CACHE_TTL_SECONDS = 30

_redis_client = None
_redis_url_cached = None


def get_redis_client():
    global _redis_client, _redis_url_cached
    redis_url = (os.environ.get("REDIS_URL") or "").strip() or None
    if not redis_url:
        _redis_client = None
        _redis_url_cached = None
        return None
    if _redis_client is None or _redis_url_cached != redis_url:
        _redis_client = redis.Redis.from_url(
            redis_url,
            socket_connect_timeout=2,
            socket_timeout=2,
            decode_responses=True,
        )
        _redis_url_cached = redis_url
    return _redis_client


def check_redis_status():
    client = get_redis_client()
    if client is None:
        return "disabled"
    try:
        client.ping()
        return "connected"
    except Exception as exc:
        logger.warning("Redis unavailable, falling back to PostgreSQL: %s", exc)
        return "fallback"


def get_cached_hospitals():
    client = get_redis_client()
    if client is None:
        return None
    try:
        raw = client.get(HOSPITALS_CACHE_KEY)
        if not raw:
            return None
        return json.loads(raw)
    except Exception as exc:
        logger.warning("Redis GET failed, falling back to PostgreSQL: %s", exc)
        return None


def set_cached_hospitals(hospitals):
    client = get_redis_client()
    if client is None:
        return
    try:
        client.setex(HOSPITALS_CACHE_KEY, HOSPITALS_CACHE_TTL_SECONDS, json.dumps(hospitals))
    except Exception as exc:
        logger.warning("Redis SETEX failed, continuing without cache write: %s", exc)


def invalidate_hospitals_cache():
    client = get_redis_client()
    if client is None:
        return
    try:
        client.delete(HOSPITALS_CACHE_KEY)
    except Exception as exc:
        logger.warning("Redis DELETE failed, continuing without cache invalidation: %s", exc)


def get_db_connection():
    dsn = os.environ.get("DATABASE_URL")
    if not dsn:
        raise RuntimeError("DATABASE_URL environment variable is not configured")
    return psycopg2.connect(dsn, connect_timeout=5)


def serialize_hospital(row):
    return {
        "id": row["id"],
        "name": row["name"],
        "district": row["district"],
        "icu_beds_available": row["icu_beds_available"],
        "trauma_beds_available": row["trauma_beds_available"],
        "er_wait_minutes": row["er_wait_minutes"],
        "updated_at": row["updated_at"].isoformat() if row["updated_at"] else None,
    }


def serialize_ambulance(row):
    return {
        "id": row["id"],
        "unit_code": row["unit_code"],
        "status": row["status"],
        "latitude": float(row["latitude"]) if row["latitude"] is not None else None,
        "longitude": float(row["longitude"]) if row["longitude"] is not None else None,
        "assigned_hospital_id": row["assigned_hospital_id"],
        "assigned_hospital_name": row.get("assigned_hospital_name"),
        "last_ping": row["last_ping"].isoformat() if row["last_ping"] else None,
    }


def parse_non_negative_int(value, field_name):
    if isinstance(value, bool) or not isinstance(value, int):
        raise ValueError(f"{field_name} must be an integer")
    if value < 0:
        raise ValueError(f"{field_name} must be non-negative")
    return value


def parse_positive_int(value, field_name):
    if isinstance(value, bool) or not isinstance(value, int):
        raise ValueError(f"{field_name} must be an integer")
    if value <= 0:
        raise ValueError(f"{field_name} must be a positive integer")
    return value


@app.route("/health", methods=["GET"])
def health():
    hostname = socket.gethostname()
    redis_status = check_redis_status()
    try:
        with get_db_connection() as conn:
            with conn.cursor() as cur:
                cur.execute("SELECT 1;")
                cur.fetchone()
        return (
            jsonify(
                {
                    "status": "healthy",
                    "service": "dispatch-api",
                    "hostname": hostname,
                    "db": "connected",
                    "redis": redis_status,
                }
            ),
            200,
        )
    except Exception as exc:
        logger.error("Health check failed on host=%s: %s", hostname, exc)
        return (
            jsonify(
                {
                    "status": "unhealthy",
                    "service": "dispatch-api",
                    "hostname": hostname,
                    "db": "disconnected",
                    "redis": redis_status,
                }
            ),
            500,
        )


@app.route("/api/beds", methods=["GET"])
def get_beds():
    hostname = socket.gethostname()
    cached_hospitals = get_cached_hospitals()
    if cached_hospitals is not None:
        return jsonify({"hostname": hostname, "hospitals": cached_hospitals, "cache": "hit"}), 200

    try:
        with get_db_connection() as conn:
            with conn.cursor(cursor_factory=RealDictCursor) as cur:
                cur.execute(
                    """
                    SELECT id, name, district, icu_beds_available,
                           trauma_beds_available, er_wait_minutes, updated_at
                    FROM hospitals
                    ORDER BY id ASC;
                    """
                )
                rows = cur.fetchall()
        hospitals = [serialize_hospital(row) for row in rows]
        set_cached_hospitals(hospitals)
        return jsonify({"hostname": hostname, "hospitals": hospitals, "cache": "miss"}), 200
    except Exception as exc:
        logger.error("Failed to fetch hospitals: %s", exc)
        return jsonify({"error": "Database error fetching hospital beds", "hostname": hostname}), 500


@app.route("/api/beds/update", methods=["POST"])
def update_beds():
    hostname = socket.gethostname()
    payload = request.get_json(silent=True)
    if not isinstance(payload, dict):
        return jsonify({"error": "Invalid JSON body", "hostname": hostname}), 400

    try:
        hospital_id = parse_positive_int(payload.get("hospital_id"), "hospital_id")
        icu_beds = parse_non_negative_int(payload.get("icu_beds_available"), "icu_beds_available")
        trauma_beds = parse_non_negative_int(payload.get("trauma_beds_available"), "trauma_beds_available")
        er_wait = parse_non_negative_int(payload.get("er_wait_minutes"), "er_wait_minutes")
    except ValueError as exc:
        return jsonify({"error": str(exc), "hostname": hostname}), 400

    try:
        with get_db_connection() as conn:
            with conn.cursor(cursor_factory=RealDictCursor) as cur:
                cur.execute(
                    """
                    UPDATE hospitals
                    SET icu_beds_available = %s,
                        trauma_beds_available = %s,
                        er_wait_minutes = %s,
                        updated_at = NOW()
                    WHERE id = %s
                    RETURNING id, name, district, icu_beds_available,
                              trauma_beds_available, er_wait_minutes, updated_at;
                    """,
                    (icu_beds, trauma_beds, er_wait, hospital_id),
                )
                row = cur.fetchone()
            conn.commit()

        if row is None:
            return jsonify({"error": "Hospital not found", "hostname": hostname}), 404

        invalidate_hospitals_cache()

        logger.info(
            "Updated beds hospital_id=%s name=%s icu_beds=%s trauma_beds=%s er_wait=%s",
            row["id"],
            row["name"],
            row["icu_beds_available"],
            row["trauma_beds_available"],
            row["er_wait_minutes"],
        )
        if row["icu_beds_available"] == 0:
            logger.warning(
                "[CRITICAL_ICU_ALERT] hospital_id=%s name=%s icu_beds=0",
                row["id"],
                row["name"],
            )

        return jsonify({"hostname": hostname, "hospital": serialize_hospital(row)}), 200
    except Exception as exc:
        logger.error("Failed to update hospital beds: %s", exc)
        return jsonify({"error": "Database error updating beds", "hostname": hostname}), 500


@app.route("/api/ambulances", methods=["GET"])
def get_ambulances():
    hostname = socket.gethostname()
    try:
        with get_db_connection() as conn:
            with conn.cursor(cursor_factory=RealDictCursor) as cur:
                cur.execute(
                    """
                    SELECT a.id, a.unit_code, a.status, a.latitude, a.longitude,
                           a.assigned_hospital_id, a.last_ping,
                           h.name AS assigned_hospital_name
                    FROM ambulances a
                    LEFT JOIN hospitals h ON a.assigned_hospital_id = h.id
                    ORDER BY a.id ASC;
                    """
                )
                rows = cur.fetchall()
        ambulances = [serialize_ambulance(row) for row in rows]
        return jsonify({"hostname": hostname, "ambulances": ambulances}), 200
    except Exception as exc:
        logger.error("Failed to fetch ambulances: %s", exc)
        return jsonify({"error": "Database error fetching ambulances", "hostname": hostname}), 500


@app.route("/api/dispatch", methods=["POST"])
def dispatch_ambulance():
    hostname = socket.gethostname()
    payload = request.get_json(silent=True)
    if not isinstance(payload, dict):
        return jsonify({"error": "Invalid JSON body", "hostname": hostname}), 400

    try:
        ambulance_id = parse_positive_int(payload.get("ambulance_id"), "ambulance_id")
        hospital_id = parse_positive_int(payload.get("hospital_id"), "hospital_id")
    except ValueError as exc:
        return jsonify({"error": str(exc), "hostname": hostname}), 400

    try:
        with get_db_connection() as conn:
            with conn.cursor(cursor_factory=RealDictCursor) as cur:
                # Lock hospital row for atomic bed decrement
                cur.execute(
                    """
                    SELECT id, name, district, icu_beds_available,
                           trauma_beds_available, er_wait_minutes, updated_at
                    FROM hospitals
                    WHERE id = %s
                    FOR UPDATE;
                    """,
                    (hospital_id,),
                )
                hospital_row = cur.fetchone()
                if hospital_row is None:
                    conn.rollback()
                    return jsonify({"error": "Hospital not found", "hostname": hostname}), 404

                cur.execute(
                    """
                    UPDATE ambulances
                    SET status = 'DISPATCHED',
                        assigned_hospital_id = %s,
                        last_ping = NOW()
                    WHERE id = %s
                    RETURNING id, unit_code, status, latitude, longitude,
                              assigned_hospital_id, last_ping;
                    """,
                    (hospital_id, ambulance_id),
                )
                ambulance_row = cur.fetchone()
                if ambulance_row is None:
                    conn.rollback()
                    return jsonify({"error": "Ambulance not found", "hostname": hostname}), 404

                if hospital_row["icu_beds_available"] > 0:
                    cur.execute(
                        """
                        UPDATE hospitals
                        SET icu_beds_available = icu_beds_available - 1,
                            updated_at = NOW()
                        WHERE id = %s
                        RETURNING id, name, district, icu_beds_available,
                                  trauma_beds_available, er_wait_minutes, updated_at;
                        """,
                        (hospital_id,),
                    )
                    hospital_row = cur.fetchone()
                else:
                    cur.execute(
                        """
                        UPDATE hospitals
                        SET updated_at = NOW()
                        WHERE id = %s
                        RETURNING id, name, district, icu_beds_available,
                                  trauma_beds_available, er_wait_minutes, updated_at;
                        """,
                        (hospital_id,),
                    )
                    hospital_row = cur.fetchone()

                ambulance_row["assigned_hospital_name"] = hospital_row["name"]
            conn.commit()

        invalidate_hospitals_cache()

        logger.info(
            "Dispatched ambulance_id=%s unit_code=%s to hospital_id=%s name=%s (icu_remaining=%s)",
            ambulance_row["id"],
            ambulance_row["unit_code"],
            hospital_row["id"],
            hospital_row["name"],
            hospital_row["icu_beds_available"],
        )
        if hospital_row["icu_beds_available"] == 0:
            logger.warning(
                "[CRITICAL_ICU_ALERT] hospital_id=%s name=%s icu_beds=0",
                hospital_row["id"],
                hospital_row["name"],
            )

        return (
            jsonify(
                {
                    "hostname": hostname,
                    "ambulance": serialize_ambulance(ambulance_row),
                    "hospital": serialize_hospital(hospital_row),
                }
            ),
            200,
        )
    except Exception as exc:
        logger.error("Failed to dispatch ambulance: %s", exc)
        return jsonify({"error": "Database error during dispatch", "hostname": hostname}), 500


@app.route("/admin", methods=["GET"])
def admin_panel():
    logger.info("Accessed /admin endpoint from remote_addr=%s", request.remote_addr)
    return jsonify({"panel": "Internal Dispatch Admin"}), 200


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000, debug=False)
