variable "region" {
  type    = string
  default = "us-east-1"
}

variable "project" {
  type    = string
  default = "photo-auto-tagger"
}

variable "min_confidence" {
  description = "Only keep labels Rekognition is at least this sure about (0-100)"
  type        = number
  default     = 80
}
