#!/usr/bin/env python3
"""Publish the 36 devotional artworks from tool/devotional_admin_export/ to Firestore
for the `devotional` (Bhakti Rang) flavor, matching the pixel_art_admin RemoteArtwork schema:

- Doc path: pixel_art/devotional/artworks/rmt_<id>_<timestamp>
- Bumps pixel_art/devotional.catalogVersion

Usage:
    python3 tool/upload_devotional_artworks.py --dry-run
    python3 tool/upload_devotional_artworks.py --key /path/to/om108-5c015-firebase-adminsdk.json
"""

import argparse
import glob
import json
import os
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
EXPORT_DIR = os.path.join(ROOT, "tool", "devotional_admin_export")
SPEC_PATH = os.path.join(ROOT, "tool", "devotional_artwork_spec.json")
DEFAULT_KEY = os.path.expanduser(
    "~/Downloads/om108-5c015-firebase-adminsdk-fbsvc-d17fdb4254.json"
)


def load_artworks():
    with open(SPEC_PATH, "r", encoding="utf-8") as f:
        spec_order = {entry["id"]: idx for idx, entry in enumerate(json.load(f))}

    artworks = []
    for path in sorted(glob.glob(os.path.join(EXPORT_DIR, "*.json"))):
        with open(path, "r", encoding="utf-8") as f:
            art = json.load(f)
        art["_sortOrder"] = spec_order.get(art["id"], 999)
        artworks.append(art)

    artworks.sort(key=lambda a: a["_sortOrder"])
    return artworks


def main():
    parser = argparse.ArgumentParser(
        description="Upload devotional artworks to Firestore (pixel_art/devotional)."
    )
    parser.add_argument(
        "--key",
        default=DEFAULT_KEY,
        help="Path to Firebase Admin SDK service account JSON.",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Print what would be uploaded without writing to Firestore.",
    )
    args = parser.parse_args()

    artworks = load_artworks()
    print(f"Loaded {len(artworks)} devotional artworks from {EXPORT_DIR}")
    for art in artworks:
        print(
            f"  - {art['id']:16s} | {art['name']:20s} | {art['category']:10s} | "
            f"{art['gridWidth']}x{art['gridHeight']} | diff={art['difficulty']} | "
            f"premium={art['isPremium']}"
        )

    if args.dry_run:
        print("\nDry run complete. No Firestore writes performed.")
        return

    if not os.path.exists(args.key):
        raise FileNotFoundError(
            f"Service account key not found at: {args.key}\n"
            "Pass --key /path/to/service-account.json"
        )

    import firebase_admin
    from firebase_admin import credentials, firestore

    cred = credentials.Certificate(args.key)
    firebase_admin.initialize_app(cred)
    db = firestore.client()

    batch = db.batch()
    now_ms = int(time.time() * 1000)

    for idx, art in enumerate(artworks):
        doc_id = f"rmt_{art['id']}_{now_ms}"
        doc_ref = (
            db.collection("pixel_art")
            .document("devotional")
            .collection("artworks")
            .document(doc_id)
        )
        data = {
            "id": doc_id,
            "name": art["name"],
            "category": art["category"],
            "gridWidth": art["gridWidth"],
            "gridHeight": art["gridHeight"],
            "grid": art["grid"],
            "colorMap": art["colorMap"],
            "difficulty": art["difficulty"],
            "isPremium": art["isPremium"],
            "visible": True,
            "sortOrder": idx + 1,
            "createdAt": firestore.SERVER_TIMESTAMP,
            "updatedAt": firestore.SERVER_TIMESTAMP,
        }
        batch.set(doc_ref, data)
        print(f"Queued: pixel_art/devotional/artworks/{doc_id}")

    flavor_ref = db.collection("pixel_art").document("devotional")
    batch.set(
        flavor_ref,
        {
            "catalogVersion": firestore.Increment(1),
            "updatedAt": firestore.SERVER_TIMESTAMP,
        },
        merge=True,
    )

    batch.commit()
    updated = flavor_ref.get().to_dict()
    print(
        f"\nPublished {len(artworks)} artworks to pixel_art/devotional! "
        f"New catalogVersion: {updated.get('catalogVersion')}"
    )


if __name__ == "__main__":
    main()
