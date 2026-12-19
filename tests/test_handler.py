"""Unit tests that run offline: AWS calls are replaced with fakes."""

import os
import sys
import unittest
from decimal import Decimal
from unittest import mock

os.environ.setdefault("TABLE_NAME", "test-table")
os.environ.setdefault("AWS_DEFAULT_REGION", "us-east-1")
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "src"))

with mock.patch("boto3.client"), mock.patch("boto3.resource"):
    import handler  # noqa: E402


def s3_event(key):
    return {"Records": [{"s3": {"bucket": {"name": "photos"}, "object": {"key": key}}}]}


class HandlerTests(unittest.TestCase):
    def setUp(self):
        handler.rekognition = mock.Mock()
        handler.table = mock.Mock()
        handler.rekognition.detect_labels.return_value = {
            "Labels": [
                {"Name": "Lawn Mower", "Confidence": 98.734},
                {"Name": "Tool", "Confidence": 96.21},
            ]
        }

    def test_saves_labels_to_dynamodb(self):
        handler.lambda_handler(s3_event("uploads/mower.jpg"), None)
        item = handler.table.put_item.call_args.kwargs["Item"]
        self.assertEqual(item["image_key"], "uploads/mower.jpg")
        self.assertEqual(item["top_label"], "Lawn Mower")
        self.assertEqual(item["keywords"], ["lawn mower", "tool"])
        self.assertEqual(item["labels"][0]["confidence"], Decimal("98.7"))

    def test_decodes_url_encoded_keys(self):
        handler.lambda_handler(s3_event("uploads/push+mower%281%29.jpg"), None)
        call = handler.rekognition.detect_labels.call_args.kwargs
        self.assertEqual(call["Image"]["S3Object"]["Name"], "uploads/push mower(1).jpg")

    def test_no_labels_is_unknown(self):
        handler.rekognition.detect_labels.return_value = {"Labels": []}
        handler.lambda_handler(s3_event("uploads/blank.jpg"), None)
        self.assertEqual(handler.table.put_item.call_args.kwargs["Item"]["top_label"], "Unknown")


if __name__ == "__main__":
    unittest.main()
