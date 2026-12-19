# Listing photo auto-tagger

Upload a product photo and get searchable labels automatically. I built it for my resale business: instead of typing tags for every lawn mower, trimmer or blower photo, S3 + Lambda + Amazon Rekognition tag them and store the results in DynamoDB.

## Architecture

```
aws s3 cp photo.jpg ──▶ S3 bucket (uploads/)
                            │  ObjectCreated event (.jpg / .jpeg / .png)
                            ▼
                     Lambda (Python 3.13) ──▶ Rekognition DetectLabels
                            │
                            ▼
                     DynamoDB table ── image_key · labels · keywords · top_label
                            │
                            └──▶ CloudWatch Logs (7-day retention)
```

| Piece | Why |
|---|---|
| **S3 event notification** | Event-driven: nothing runs (or costs money) until a photo arrives. Filtered to `uploads/` and image suffixes, so the function can't trigger itself. |
| **Lambda** | Reads the event, calls Rekognition directly against the S3 object (no download), and writes one row per image. |
| **Rekognition DetectLabels** | Managed computer vision. `MinConfidence=80` drops low-quality guesses. |
| **DynamoDB (on-demand)** | Single-table key/value storage, $0 when idle, and fast lookups by image key. |
| **IAM** | Least privilege: `s3:GetObject` only on `uploads/*`, `dynamodb:PutItem` only on this table, logs only to its own log group. |
| **Terraform** | The whole stack (13 resources) deploys and tears down with one command. Terraform zips the Lambda code itself. |

## Cost

Practically $0. Rekognition is about $0.001 per image (free for the first 12 months on new accounts, up to the free tier limit). Lambda, DynamoDB on-demand, S3 and CloudWatch stay within the free tier at this volume. Uploads auto-delete after 30 days.

## Run it

```powershell
cd infra
terraform init
terraform apply            # type yes
# tag a photo (the command is printed as the upload_example output)
aws s3 cp .\mower.jpg s3://<bucket>/uploads/mower.jpg
# see results (printed as read_example)
aws dynamodb scan --table-name photo-auto-tagger-labels --query "Items[].{image:image_key.S,top:top_label.S,keywords:join(', ', keywords.L[].S)}" --output table
# when finished
terraform destroy
```

Unit tests run offline, with no AWS account needed:

```
pip install boto3
python -m unittest discover -s tests -v
```

## Decisions and trade-offs

- **Rekognition reads from S3 directly** instead of Lambda downloading the bytes. That's less code, less memory and faster.
- **Clients are created outside the handler**, so warm invocations reuse connections.
- **URL-decoding keys** (`unquote_plus`): S3 events encode spaces as `+`. Without this, a photo named `push mower.jpg` would fail. There's a unit test for it.
- **Not built yet, by choice:** a DLQ or retries for failed images, and image size validation (Rekognition limits S3 images to 15 MB).

## What I'd add next

- Use labels to auto-draft an eBay listing title and category (Amazon Bedrock)
- API Gateway + a small web page to upload from a phone and search by keyword
- A DynamoDB GSI on `top_label` to query "all mowers"
- An SQS dead-letter queue and a CloudWatch alarm on Lambda errors
