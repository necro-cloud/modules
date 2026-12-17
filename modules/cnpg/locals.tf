locals {
  // Namespaces requiring access to the database
  access_namespaces = [for config in var.clients : config.namespace]

  // CNPG Role mapping from module input
  managed_roles = [for index, client in var.clients : {
    "bypassrls"       = false
    "comment"         = "${client.user} user for postgresql"
    "connectionLimit" = -1
    "createdb"        = true
    "createrole"      = true
    "ensure"          = "present"
    "inherit"         = true
    "login"           = true
    "name"            = client.user
    "passwordSecret" = {
      "name" = kubernetes_manifest.client_database_credentials_sync[index].object.spec.target.name
    }
    "replication" = false
    "superuser"   = false
  }]

  // PG Admin Configuration Setup
  pgadmin_servers = {
    for index, client in concat(var.clients, [{ user = "keycloak", database = "keycloak" }]) : "${index + 1}" => {
      "Name"                = client.database
      "Group"               = "PostgreSQL Server Access",
      "Host"                = "${var.cluster_name}-rw"
      "Port"                = 5432
      "MaintenanceDB"       = client.database
      "Username"            = client.user
      "Shared"              = true
      "SSLMode"             = var.enable_internal_tls_certificates ? "require" : "disable"
      "Comment"             = "PostgreSQL Server Access for Database: ${client.database}"
      "SSLCert"             = var.enable_internal_tls_certificates ? "/mnt/certs/${client.user}/tls.crt" : null
      "SSLKey"              = var.enable_internal_tls_certificates ? "/mnt/certs/${client.user}/tls.key" : null
      "SSLRootCert"         = var.enable_internal_tls_certificates ? "/mnt/certs/${client.user}/ca.crt" : null
      "PasswordExecCommand" = "cat /mnt/passwords/${client.user}/password"
    }
  }

  // Cluster sizing for the PostgreSQL cluster
  size_lookup = {
    small  = 1
    medium = 2
    large  = 3
  }

  // Ingress IP addresses to be added to the host alias
  ingress_hosts = var.enable_sso ? [
    for ip in data.kubernetes_service_v1.ingress_ip_address[0].status[0].load_balancer[0].ingress : {
      ip        = ip.ip
      hostnames = ["${var.sso_host_name}.${var.domain}"]
    }
  ] : []

  pg_admin_sso_config = <<EOL
import os

SERVER_MODE = True
AUTHENTICATION_SOURCES = ['oauth2', 'internal']
OAUTH2_AUTO_CREATE_USER = True
OAUTH2_CONFIG = [{
  'OAUTH2_NAME': 'Keycloak',
  'OAUTH2_DISPLAY_NAME': 'Keycloak',
  'OAUTH2_CLIENT_ID': 'database-client',
  'OAUTH2_CLIENT_SECRET': os.environ.get('SSO_CLIENT_KEY', ''),
  'OAUTH2_TOKEN_URL': "https://${var.sso_host_name}.${var.domain}/realms/Necronizer's%20Cloud%20Internal%20Services/protocol/openid-connect/token",
  'OAUTH2_AUTHORIZATION_URL': "https://${var.sso_host_name}.${var.domain}/realms/Necronizer's%20Cloud%20Internal%20Services/protocol/openid-connect/auth",
  'OAUTH2_API_BASE_URL': "https://${var.sso_host_name}.${var.domain}/realms/Necronizer's%20Cloud%20Internal%20Services/",
  'OAUTH2_USERINFO_ENDPOINT': "https://${var.sso_host_name}.${var.domain}/realms/Necronizer's%20Cloud%20Internal%20Services/protocol/openid-connect/userinfo",
  'OAUTH2_SCOPE': 'openid email profile',
  'OAUTH2_BUTTON_COLOR': '#696969',
  'OAUTH2_SERVER_METADATA_URL': "https://${var.sso_host_name}.${var.domain}/realms/Necronizer's%20Cloud%20Internal%20Services/.well-known/openid-configuration"
}]
  EOL
}
