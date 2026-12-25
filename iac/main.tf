terraform {
  required_version = ">= 1.6.0"
  required_providers {
    aws     = { source = "hashicorp/aws", version = "~> 5.0" }
    google  = { source = "hashicorp/google", version = "~> 5.0" }
    azurerm = { source = "hashicorp/azurerm", version = "~> 3.100" }
  }
}

variable "project_suffix" {
  description = "Unique naming suffix for ECE4307 Ambulance Dispatch Multi-Cloud DR"
  type        = string
  default     = "ece4307-amb-dr-997887"
}

variable "gcp_project_id" {
  description = "Active GCP Free Trial Project ID"
  type        = string
}

provider "aws" {
  region = "us-east-1"
}

provider "google" {
  project = var.gcp_project_id
  region  = "us-central1"
}

provider "azurerm" {
  features {}
  skip_provider_registration = true
}

# ==========================================================
# 1. AWS — Primary Cloud DR Network, Security & S3 Vault
# ==========================================================
resource "aws_vpc" "dr_aws_vpc" {
  cidr_block           = "10.10.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags = {
    Name    = "vpc-${var.project_suffix}"
    Course  = "ECE4307"
    Project = "Ambulance-Dispatch"
  }
}

resource "aws_subnet" "dr_aws_private" {
  vpc_id                  = aws_vpc.dr_aws_vpc.id
  cidr_block              = "10.10.1.0/24"
  map_public_ip_on_launch = false
  tags = {
    Name   = "subnet-${var.project_suffix}-private"
    Course = "ECE4307"
  }
}

resource "aws_security_group" "dr_aws_sg" {
  name        = "secgrp-${var.project_suffix}"
  description = "Zero-trust DR isolation SG for Ambulance Dispatch"
  vpc_id      = aws_vpc.dr_aws_vpc.id

  egress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name   = "sg-${var.project_suffix}"
    Course = "ECE4307"
  }
}

resource "aws_s3_bucket" "dr_aws" {
  bucket        = "aws-${var.project_suffix}"
  force_destroy = true
  tags = {
    Course  = "ECE4307"
    Project = "Ambulance-Dispatch"
    Role    = "MultiCloud-DR"
  }
}

resource "aws_s3_bucket_public_access_block" "dr_aws_pab" {
  bucket                  = aws_s3_bucket.dr_aws.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "dr_aws_ver" {
  bucket = aws_s3_bucket.dr_aws.id
  versioning_configuration {
    status = "Enabled"
  }
}

# ==========================================================
# 2. GCP — Secondary DR VPC, Firewall & Hardened GCS Vault
# ==========================================================
resource "google_compute_network" "dr_gcp_vpc" {
  name                    = "vpc-${var.project_suffix}"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "dr_gcp_private" {
  name          = "subnet-${var.project_suffix}"
  ip_cidr_range = "10.20.1.0/24"
  region        = "us-central1"
  network       = google_compute_network.dr_gcp_vpc.id
}

resource "google_compute_firewall" "dr_gcp_fw" {
  name    = "fw-${var.project_suffix}-deny-public"
  network = google_compute_network.dr_gcp_vpc.name

  deny {
    protocol = "all"
  }

  source_ranges = ["0.0.0.0/0"]
  priority      = 1000
}

resource "google_storage_bucket" "dr_gcp" {
  name                        = "gcp-${var.project_suffix}"
  location                    = "US-CENTRAL1"
  force_destroy               = true
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  versioning {
    enabled = true
  }

  labels = {
    course  = "ece4307"
    project = "ambulance-dispatch"
    role    = "multicloud-dr"
  }
}

# ==========================================================
# 3. Azure — Tertiary DR VNet, NSG & Private Blob Vault
# ==========================================================
resource "azurerm_resource_group" "dr_rg" {
  name     = "rg-${var.project_suffix}"
  location = "East US"
  tags = {
    Course  = "ECE4307"
    Project = "Ambulance-Dispatch"
  }
}

resource "azurerm_virtual_network" "dr_azure_vnet" {
  name                = "vnet-${var.project_suffix}"
  address_space       = ["10.30.0.0/16"]
  location            = azurerm_resource_group.dr_rg.location
  resource_group_name = azurerm_resource_group.dr_rg.name
  tags = {
    Course  = "ECE4307"
    Project = "Ambulance-Dispatch"
  }
}

resource "azurerm_subnet" "dr_azure_private" {
  name                 = "snet-dr-private"
  resource_group_name  = azurerm_resource_group.dr_rg.name
  virtual_network_name = azurerm_virtual_network.dr_azure_vnet.name
  address_prefixes     = ["10.30.1.0/24"]
}

resource "azurerm_network_security_group" "dr_azure_nsg" {
  name                = "nsg-${var.project_suffix}"
  location            = azurerm_resource_group.dr_rg.location
  resource_group_name = azurerm_resource_group.dr_rg.name
  tags = {
    Course  = "ECE4307"
    Project = "Ambulance-Dispatch"
  }
}

resource "azurerm_storage_account" "dr_azure" {
  name                            = "stambdr997887"
  resource_group_name             = azurerm_resource_group.dr_rg.name
  location                        = azurerm_resource_group.dr_rg.location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false
  tags = {
    Course  = "ECE4307"
    Project = "Ambulance-Dispatch"
    Role    = "MultiCloud-DR"
  }
}

resource "azurerm_storage_container" "dr_azure_container" {
  name                  = "ambulance-dr-backups"
  storage_account_name  = azurerm_storage_account.dr_azure.name
  container_access_type = "private"
}

# ==========================================================
# Outputs for Implementation Guide Evidence
# ==========================================================
output "aws_dr_stack" {
  value = {
    vpc_id    = aws_vpc.dr_aws_vpc.id
    subnet_id = aws_subnet.dr_aws_private.id
    s3_bucket = aws_s3_bucket.dr_aws.bucket
  }
}

output "gcp_dr_stack" {
  value = {
    vpc_name   = google_compute_network.dr_gcp_vpc.name
    subnet     = google_compute_subnetwork.dr_gcp_private.name
    gcs_bucket = google_storage_bucket.dr_gcp.name
  }
}

output "azure_dr_stack" {
  value = {
    vnet_name       = azurerm_virtual_network.dr_azure_vnet.name
    storage_account = azurerm_storage_account.dr_azure.name
    blob_container  = azurerm_storage_container.dr_azure_container.name
  }
}
