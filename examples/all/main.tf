terraform {
  required_providers {
    random = {
      source  = "hashicorp/random"
      version = "3.9.1"
    }
  }
}

# Intentionally declared before its inputs.
resource "random_pet" "label" {
  prefix = "demo-${random_id.tag.hex}"
  length = random_integer.words.result
}

resource "random_bytes" "entropy" {
  length = 12
}

resource "random_id" "tag" {
  byte_length = 4
  keepers = {
    scope = random_uuid.scope.result
  }
}

resource "random_integer" "words" {
  min = 2
  max = 3
}

resource "random_password" "credential" {
  length  = 20
  special = false
}

resource "random_shuffle" "zones" {
  input        = ["east", "west", "north"]
  result_count = 2
  depends_on   = [random_pet.label]
}

resource "random_string" "tag" {
  length  = 8
  special = false
  upper   = false
}

resource "random_uuid" "scope" {}

resource "random_uuid4" "v4" {}

resource "random_uuid7" "v7" {}

output "name" {
  value = random_pet.label.id
}

output "zones" {
  value = random_shuffle.zones.result
}

output "password" {
  value     = random_password.credential.result
  sensitive = true
}
