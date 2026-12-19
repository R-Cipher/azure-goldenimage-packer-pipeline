resource "azurerm_resource_group" "main" {
  name     = "rg-golden-images-${var.yourname}"
  location = var.location
  tags     = var.tags
}

resource "azurerm_shared_image_gallery" "main" {
  name                = "gal_golden_images_${var.yourname}"
  resource_group_name = azurerm_resource_group.main.name
  location            = var.location
  description         = "Golden VM Images - CIS hardened, built by Packer"
  tags                = var.tags
}

resource "azurerm_shared_image" "rhel10_cis" {
  name                = "rhel-10-cis"
  gallery_name        = azurerm_shared_image_gallery.main.name
  resource_group_name = azurerm_resource_group.main.name
  location            = var.location
  os_type             = "Linux"
  hyper_v_generation  = "V2"

  identifier {
    publisher = "RomyCloudEngineering"
    offer     = "RHEL"
    sku       = "10-CIS-Hardened"
  }

  tags = var.tags
}

resource "azuread_application" "packer" {
  display_name = "sp-packer-golden-images-${var.yourname}"
  owners       = [data.azuread_client_config.current.object_id]
}

resource "azuread_service_principal" "packer" {
  client_id                    = azuread_application.packer.client_id
  app_role_assignment_required = false
  owners                       = [data.azuread_client_config.current.object_id]
}

resource "azuread_service_principal_password" "packer" {
  service_principal_id = azuread_service_principal.packer.id

  rotate_when_changed = {
    rotation_id = "v1"
  }
}

resource "azurerm_role_assignment" "packer_contributor" {
  scope                = azurerm_resource_group.main.id
  role_definition_name = "Contributor"
  principal_id         = azuread_service_principal.packer.object_id
}
