// Fetching Traefik's Ingress IP address
data "kubernetes_service_v1" "ingress_ip_address" {
  count = var.enable_sso ? 1 : 0
  metadata {
    name      = "traefik"
    namespace = "traefik"
  }
}

// PG Admin Deployment for PostgreSQL UI Service
resource "kubernetes_deployment" "pgadmin" {
  count = var.enable_ui ? 1 : 0
  metadata {
    name      = "pgadmin"
    namespace = kubernetes_namespace.namespace.metadata[0].name
  }

  spec {
    replicas = 1
    selector {
      match_labels = {
        app         = var.app_name
        component   = "pod"
        used-for    = "pgadmin"
        "pg-access" = true
      }
    }
    template {
      metadata {
        labels = {
          app         = var.app_name
          component   = "pod"
          used-for    = "pgadmin"
          "pg-access" = true
        }
      }
      spec {

        // Host Aliases for SSO Configuration
        dynamic "host_aliases" {
          for_each = local.ingress_hosts
          content {
            ip        = host_aliases.value.ip
            hostnames = host_aliases.value.hostnames
          }
        }

        container {
          name  = "pgadmin"
          image = "${var.repository}/${var.image}:${var.tag}"

          env_from {
            secret_ref {
              name = kubernetes_manifest.pgadmin_credentials_sync[0].object.spec.target.name
            }
          }

          env {
            name  = "PGADMIN_DISABLE_POSTFIX"
            value = true
          }

          env {
            name  = "PGADMIN_CONFIG_ENABLE_PSQL"
            value = "True"
          }

          dynamic "env_from" {
            for_each = var.enable_sso ? [true] : []
            content {
              secret_ref {
                name = kubernetes_manifest.sso_client_secret_sync[0].object.spec.target.name
              }
            }
          }

          volume_mount {
            name       = "servers-configuration"
            mount_path = "/pgadmin4/servers.json"
            sub_path   = "servers.json"
            read_only  = true
          }

          dynamic "volume_mount" {
            for_each = var.enable_sso ? [true] : []
            content {
              name       = "pgadmin-config"
              mount_path = "/pgadmin4/config_local.py"
              sub_path   = "config_local.py"
              read_only  = true
            }
          }

          volume_mount {
            name       = "client-passwords"
            mount_path = "/mnt/passwords"
          }

          dynamic "volume_mount" {
            for_each = var.enable_internal_tls_certificates ? [true] : []
            content {
              name       = "client-certificates"
              mount_path = "/mnt/certs"
            }
          }
        }

        dynamic "container" {
          for_each = var.enable_internal_tls_certificates ? [true] : []
          content {
            name  = "proxy"
            image = "${var.proxy_repository}/${var.proxy_image}:${var.proxy_tag}"

            port {
              container_port = 443
              name           = "https"
            }

            volume_mount {
              name       = "internal-certificate"
              mount_path = "/mnt/ssl"
            }

            volume_mount {
              name       = "nginx-config"
              mount_path = "/etc/nginx"
            }

            liveness_probe {
              exec {
                command = ["curl", "--cacert", "/mnt/ssl/ca.crt", "https://localhost:443/health"]
              }

              initial_delay_seconds = 5
              period_seconds        = 30
            }

            readiness_probe {
              exec {
                command = ["curl", "--cacert", "/mnt/ssl/ca.crt", "https://localhost:443/health"]
              }

              initial_delay_seconds = 5
              period_seconds        = 30
            }
          }
        }

        // NGINX Configuration for TLS
        dynamic "volume" {
          for_each = var.enable_internal_tls_certificates ? [true] : []
          content {
            name = "nginx-config"
            config_map {
              name = kubernetes_config_map.nginx_conf[0].metadata[0].name
            }
          }
        }

        // Servers Configuration
        volume {
          name = "servers-configuration"
          config_map {
            name = kubernetes_config_map.pgadmin_servers_configuration[0].metadata[0].name
          }
        }

        // Internal Certificates for TLS
        dynamic "volume" {
          for_each = var.enable_internal_tls_certificates ? [true] : []
          content {
            name = "internal-certificate"
            secret {
              secret_name = kubernetes_manifest.pgadmin_internal_certificate[0].manifest.spec.secretName
            }
          }
        }

        // PostgreSQL Client Certificates Projected Volume
        dynamic "volume" {
          for_each = var.enable_internal_tls_certificates ? [true] : []
          content {
            name = "client-certificates"
            projected {
              sources {
                secret {
                  name = kubernetes_manifest.client_keycloak_certificate[0].manifest.spec.secretName

                  items {
                    key  = "ca.crt"
                    path = "keycloak/ca.crt"
                  }
                  items {
                    key  = "tls.crt"
                    path = "keycloak/tls.crt"
                  }
                  items {
                    key  = "tls.key"
                    path = "keycloak/tls.key"
                  }
                }

                dynamic "secret" {
                  for_each = kubernetes_manifest.client_certificates
                  content {
                    name = secret.value.manifest.spec.secretName

                    items {
                      key  = "ca.crt"
                      path = "${split("-", secret.value.manifest.spec.secretName)[1]}/ca.crt"
                    }
                    items {
                      key  = "tls.crt"
                      path = "${split("-", secret.value.manifest.spec.secretName)[1]}/tls.crt"
                    }
                    items {
                      key  = "tls.key"
                      path = "${split("-", secret.value.manifest.spec.secretName)[1]}/tls.key"
                    }
                  }
                }
              }
            }
          }
        }

        // SSO Configuration for PGAdmin
        dynamic "volume" {
          for_each = var.enable_sso ? [true] : []
          content {
            name = "pgadmin-config"
            config_map {
              name = kubernetes_config_map.pgadmin_sso_configuration[0].metadata[0].name
            }
          }
        }

        // Client Passwords Projected Volume
        volume {
          name = "client-passwords"
          projected {
            sources {
              secret {
                name = kubernetes_manifest.keycloak_database_credentials_sync.object.spec.target.name
                items {
                  key  = "password"
                  path = "keycloak/password"
                }
              }

              dynamic "secret" {
                for_each = kubernetes_manifest.client_database_credentials_sync
                content {
                  name = secret.value.object.spec.target.name
                  items {
                    key  = "password"
                    path = "${split("-", secret.value.object.spec.target.name)[1]}/password"
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
