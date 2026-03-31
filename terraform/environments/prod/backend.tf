terraform {
  backend "s3" {
    # Values populated by bootstrap.sh output
    # bucket         = "<project>-tf-state-<account_id>"
    key            = "prod/terraform.tfstate"
    region         = "us-east-1"
    # dynamodb_table = "<project>-tf-locks"
    encrypt        = true
  }
}
