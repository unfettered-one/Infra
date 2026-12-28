variable "dynamodb_tables" {
  description = "DynamoDB tables keyed by name. Defaults to provisioned billing with one read and one write unit for the table and any global secondary index."
  type = map(object({
    sort_key      = optional(bool, false)
    gsi           = optional(string, "")
    new_attribute = optional(string, "")
    billing_mode  = optional(string, "PROVISIONED")
    capacity = optional(object({
      read  = optional(number, 1)
      write = optional(number, 1)
    }))
    gsi_capacity = optional(object({
      read  = optional(number, 1)
      write = optional(number, 1)
    }))
  }))
  default = {}

  validation {
    condition = alltrue([
      for table in values(var.dynamodb_tables) :
      table.billing_mode == "PROVISIONED" || table.billing_mode == "PAY_PER_REQUEST"
    ])
    error_message = "Billing mode must be PROVISIONED or PAY_PER_REQUEST."
  }

  validation {
    condition = alltrue([
      for table in values(var.dynamodb_tables) :
      (table.capacity == null || table.billing_mode == "PROVISIONED") &&
      (table.gsi_capacity == null || (table.billing_mode == "PROVISIONED" && table.gsi != "" && table.new_attribute != ""))
    ])
    error_message = "Set capacity only in PROVISIONED mode and gsi_capacity only for a provisioned table with a configured global secondary index."
  }

  validation {
    condition = alltrue([
      for capacity in flatten([
        for table in values(var.dynamodb_tables) : concat(table.capacity[*], table.gsi_capacity[*])
      ]) : capacity.read >= 1 && capacity.write >= 1 && capacity.read == floor(capacity.read) && capacity.write == floor(capacity.write)
    ])
    error_message = "Read and write capacity must be positive whole numbers."
  }
}

resource "aws_dynamodb_table" "service_table" {
  for_each = var.dynamodb_tables

  name           = each.key
  billing_mode   = each.value.billing_mode
  read_capacity  = each.value.billing_mode == "PROVISIONED" ? try(each.value.capacity.read, 1) : null
  write_capacity = each.value.billing_mode == "PROVISIONED" ? try(each.value.capacity.write, 1) : null

  hash_key  = "pk"
  range_key = each.value.sort_key ? "sk" : null

  attribute {
    name = "pk"
    type = "S"
  }

  dynamic "attribute" {
    for_each = each.value.sort_key ? [1] : []
    content {
      name = "sk"
      type = "S"
    }
  }

  dynamic "attribute" {
    for_each = each.value.new_attribute != "" ? [1] : []
    content {
      name = each.value.new_attribute
      type = "S"
    }
  }

  dynamic "global_secondary_index" {
    for_each = each.value.gsi != "" && each.value.new_attribute != "" ? [1] : []
    content {
      name            = each.value.gsi
      hash_key        = each.value.new_attribute
      projection_type = "ALL"
      read_capacity   = each.value.billing_mode == "PROVISIONED" ? try(each.value.gsi_capacity.read, 1) : null
      write_capacity  = each.value.billing_mode == "PROVISIONED" ? try(each.value.gsi_capacity.write, 1) : null
    }
  }

  tags = {
    ManagedBy = "UnfetteredOne"
    Stage     = var.stage
    Service   = var.service_name
  }
}


output "dynamodb_table_names" {
  description = "Map of DynamoDB table names (key = table key, value = table name)"
  value       = { for k, v in aws_dynamodb_table.service_table : k => v.name }
}

output "dynamodb_table_arns" {
  description = "Map of DynamoDB table ARNs (key = table key, value = table ARN)"
  value       = { for k, v in aws_dynamodb_table.service_table : k => v.arn }
}
