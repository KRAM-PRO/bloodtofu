terraform {
  required_providers {
    random = {
      source  = "hashicorp/random"
      version = "3.9.1"
    }
  }
}

resource "random_pet" "example" {
  length = 2
}

output "name" {
  value = random_pet.example.id
}
