variable "yourname" {
  description = "Your name - used in all resource name deployments"
  type        = string
}

variable "location" {
  description = "The location where resources will be deployed"
  type        = string
  default     = "eastus"
}

variable "tags" {
  type = map(string)
  default = {
    project    = "golden-images"
    managed_by = "terraform"
  }
}