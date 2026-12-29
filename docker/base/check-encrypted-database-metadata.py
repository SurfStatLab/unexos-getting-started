#!/usr/bin/env python3
"""Probe whether Superset can read encrypted database connections with the current SECRET_KEY.

Exit 0 — ok or no connections registered yet.
Exit 42 — at least one connection is encrypted with a different key (volume reused after SUPERSET_SECRET_KEY changed).
Exit 1 — unexpected failure (Surfaces in bootstrap logs).
"""
import sys


def main() -> int:
    from superset.app import create_app

    app = create_app()
    with app.app_context():
        from superset import db
        from superset.models.core import Database

        try:
            db.session.query(Database).limit(1).all()
        except Exception as exc:
            if "Invalid decryption key" in str(exc):
                return 42
            raise
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception:
        import traceback

        traceback.print_exc()
        raise SystemExit(1)