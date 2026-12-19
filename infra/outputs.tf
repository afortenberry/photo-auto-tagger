output "bucket" {
  value = aws_s3_bucket.photos.bucket
}

output "table" {
  value = aws_dynamodb_table.labels.name
}

output "upload_example" {
  description = "Run this to tag a photo"
  value       = "aws s3 cp .\\mower.jpg s3://${aws_s3_bucket.photos.bucket}/uploads/mower.jpg"
}

output "read_example" {
  description = "Run this to see every tagged photo and its labels"
  value       = "aws dynamodb scan --table-name ${aws_dynamodb_table.labels.name} --query \"Items[].{image:image_key.S,top:top_label.S,keywords:join(', ', keywords.L[].S)}\" --output table"
}
