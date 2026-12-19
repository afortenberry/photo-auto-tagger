data "aws_caller_identity" "current" {}

# ---------------------------------------------------------------
# S3: where photos get uploaded. Private and encrypted.
# Old uploads are deleted after 30 days to keep storage at ~$0.
# ---------------------------------------------------------------
resource "aws_s3_bucket" "photos" {
  bucket        = "${var.project}-${data.aws_caller_identity.current.account_id}"
  force_destroy = true # lets `terraform destroy` remove it even with photos inside
}

resource "aws_s3_bucket_public_access_block" "photos" {
  bucket                  = aws_s3_bucket.photos.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "photos" {
  bucket = aws_s3_bucket.photos.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "photos" {
  bucket = aws_s3_bucket.photos.id
  rule {
    id     = "expire-uploads"
    status = "Enabled"
    filter {
      prefix = "uploads/"
    }
    expiration {
      days = 30
    }
  }
}

# ---------------------------------------------------------------
# DynamoDB: one row per photo with its labels. On-demand billing,
# so it costs nothing when idle.
# ---------------------------------------------------------------
resource "aws_dynamodb_table" "labels" {
  name         = "${var.project}-labels"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "image_key"

  attribute {
    name = "image_key"
    type = "S"
  }
}

# ---------------------------------------------------------------
# Lambda: the code in ../src, zipped automatically by Terraform.
# ---------------------------------------------------------------
data "archive_file" "lambda" {
  type        = "zip"
  source_file = "${path.module}/../src/handler.py"
  output_path = "${path.module}/build/handler.zip"
}

resource "aws_cloudwatch_log_group" "lambda" {
  name              = "/aws/lambda/${var.project}"
  retention_in_days = 7
}

resource "aws_lambda_function" "tagger" {
  function_name    = var.project
  role             = aws_iam_role.lambda.arn
  runtime          = "python3.13"
  handler          = "handler.lambda_handler"
  filename         = data.archive_file.lambda.output_path
  source_code_hash = data.archive_file.lambda.output_base64sha256
  timeout          = 15
  memory_size      = 256

  environment {
    variables = {
      TABLE_NAME     = aws_dynamodb_table.labels.name
      MIN_CONFIDENCE = tostring(var.min_confidence)
    }
  }

  depends_on = [aws_cloudwatch_log_group.lambda]
}

# Allow S3 to call the function, then tell S3 to do it for new images in uploads/.
resource "aws_lambda_permission" "s3" {
  statement_id   = "AllowS3Invoke"
  action         = "lambda:InvokeFunction"
  function_name  = aws_lambda_function.tagger.function_name
  principal      = "s3.amazonaws.com"
  source_arn     = aws_s3_bucket.photos.arn
  source_account = data.aws_caller_identity.current.account_id
}

resource "aws_s3_bucket_notification" "photos" {
  bucket = aws_s3_bucket.photos.id

  dynamic "lambda_function" {
    for_each = [".jpg", ".jpeg", ".png"]
    content {
      lambda_function_arn = aws_lambda_function.tagger.arn
      events              = ["s3:ObjectCreated:*"]
      filter_prefix       = "uploads/"
      filter_suffix       = lambda_function.value
    }
  }

  depends_on = [aws_lambda_permission.s3]
}
