"""Auto-tag product photos.

Triggered when an image lands in s3://<bucket>/uploads/. Sends the image to
Amazon Rekognition, keeps the confident labels, and saves them to DynamoDB so
listings can be searched by what is in the photo.
"""

import json
import logging
import os
import urllib.parse
from datetime import datetime, timezone
from decimal import Decimal

import boto3

logger = logging.getLogger()
logger.setLevel(logging.INFO)

# Created once per Lambda container and reused across invocations (faster, cheaper).
rekognition = boto3.client("rekognition")
table = boto3.resource("dynamodb").Table(os.environ["TABLE_NAME"])

MAX_LABELS = int(os.environ.get("MAX_LABELS", "10"))
MIN_CONFIDENCE = float(os.environ.get("MIN_CONFIDENCE", "80"))


def detect_labels(bucket: str, key: str) -> list[dict]:
    """Ask Rekognition what is in the image. Rekognition reads it straight from S3."""
    response = rekognition.detect_labels(
        Image={"S3Object": {"Bucket": bucket, "Name": key}},
        MaxLabels=MAX_LABELS,
        MinConfidence=MIN_CONFIDENCE,
    )
    return [
        {"name": label["Name"], "confidence": round(label["Confidence"], 1)}
        for label in response["Labels"]
    ]


def build_item(key: str, labels: list[dict]) -> dict:
    """Shape one DynamoDB row. DynamoDB needs Decimal instead of float."""
    return {
        "image_key": key,
        "labels": [
            {"name": l["name"], "confidence": Decimal(str(l["confidence"]))} for l in labels
        ],
        "keywords": [l["name"].lower() for l in labels],
        "top_label": labels[0]["name"] if labels else "Unknown",
        "tagged_at": datetime.now(timezone.utc).isoformat(),
    }


def lambda_handler(event, context):
    results = []
    for record in event.get("Records", []):
        bucket = record["s3"]["bucket"]["name"]
        # S3 URL-encodes keys in events ("my photo.jpg" arrives as "my+photo.jpg").
        key = urllib.parse.unquote_plus(record["s3"]["object"]["key"])

        labels = detect_labels(bucket, key)
        table.put_item(Item=build_item(key, labels))

        logger.info(json.dumps({"image": key, "labels": [l["name"] for l in labels]}))
        results.append({"image": key, "label_count": len(labels)})

    return {"processed": results}
