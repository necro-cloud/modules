// Fetching Traefik's Ingress IP address
data "kubernetes_service_v1" "ingress_ip_address" {
  count = var.enable_sso ? 1 : 0
  metadata {
    name      = "traefik"
    namespace = "traefik"
  }
}

// Grafana Deployment using the helm chart
resource "helm_release" "grafana" {
  name       = "grafana"
  repository = "https://grafana-community.github.io/helm-charts"
  chart      = "grafana"
  version    = "11.1.7"

  namespace = kubernetes_namespace.namespace.metadata[0].name

  values = [
    yamlencode({

      // Authentication Credentials
      admin = {
        existingSecret = kubernetes_manifest.grafana_credentials_sync.object.spec.target.name
        userKey        = "username"
        passwordKey    = "password"
      }

      // Automatically install the VictoriaMetrics Logs plugin for native VictoriaLogs support
      plugins = [
        "victoriametrics-logs-datasource"
      ]

      // Provisioning of datasources during deployment
      datasources = {
        "datasources.yaml" = {
          apiVersion = 1
          datasources = [
            {
              name      = "VictoriaMetrics"
              type      = "prometheus"
              url       = "http://victoria-metrics-victoria-metrics-single-server:8428"
              access    = "proxy"
              isDefault = true
            },
            {
              name   = "VictoriaLogs"
              type   = "victoriametrics-logs-datasource"
              url    = "http://victoria-logs-victoria-logs-single-server:9428"
              access = "proxy"
            }
          ]
        }
      }

      resources = {
        requests = {
          cpu    = "100m"
          memory = "256Mi"
        }
        limits = {
          cpu    = "500m"
          memory = "512Mi"
        }
      }

      // Persistence for dashboards, settings, and downloaded plugins
      persistence = {
        enabled          = true
        accessModes      = ["ReadWriteOnce"]
        size             = "5Gi"
        storageClassName = "local-path"
      }

      podLabels = {
        app       = var.app_name
        component = "dashboard"
      }

      // Mount Certificates and Attach them to the Grafana Instance
      extraSecretMounts = var.enable_internal_tls_certificates ? [
        {
          name        = kubernetes_manifest.internal_certificate[0].manifest.spec.secretName
          secretName  = kubernetes_manifest.internal_certificate[0].manifest.spec.secretName
          defaultMode = "0400"
          mountPath   = "/etc/grafana/ssl"
          readOnly    = true
        }
      ] : []

      // Environment Variables for the SSO Configuration
      envValueFrom = var.enable_sso ? {
        "GF_AUTH_GENERIC_OAUTH_CLIENT_SECRET" = {
          secretKeyRef = {
            name = kubernetes_manifest.sso_client_secret_sync[0].object.spec.target.name
            key : "SSO_CLIENT_KEY"
          }
        }
      } : {}

      // Hostname configuration for SSO
      hostAliases = local.ingress_hosts

      "grafana.ini" = {
        server = var.enable_internal_tls_certificates ? {
          root_url  = "https://${var.host_name}.${var.domain}"
          protocol  = "https"
          cert_file = "/etc/grafana/ssl/tls.crt"
          cert_key  = "/etc/grafana/ssl/tls.key"
          } : {
          protocol = "http"
          root_url = "https://${var.host_name}.${var.domain}"
        }
        "auth.generic_oauth" = {
          enabled              = var.enable_sso
          name                 = "Keycloak"
          allow_sign_up        = true
          client_id            = "observability-client"
          scopes               = "openid email profile offline_access roles"
          email_attribute_path = "email"
          login_attribute_path = "username"
          name_attribute_path  = "full_name"
          auth_url             = "https://${var.sso_host_name}.${var.domain}/realms/Necronizer's%20Cloud%20Internal%20Services/protocol/openid-connect/auth"
          token_url            = "https://${var.sso_host_name}.${var.domain}/realms/Necronizer's%20Cloud%20Internal%20Services/protocol/openid-connect/token"
          api_url              = "https://${var.sso_host_name}.${var.domain}/realms/Necronizer's%20Cloud%20Internal%20Services/protocol/openid-connect/userinfo"
        }
      }

      // Health checks to use HTTPS instead of HTTP
      readinessProbe = {
        httpGet = {
          scheme = var.enable_internal_tls_certificates ? "HTTPS" : "HTTP"
        }
      }
      livenessProbe = {
        httpGet = {
          scheme = var.enable_internal_tls_certificates ? "HTTPS" : "HTTP"
        }
      }

      // Service Configuration for HTTPS
      service = {
        port       = var.enable_internal_tls_certificates ? 8443 : 8080
        targetPort = 3000
        annotations = {
          "traefik.ingress.kubernetes.io/service.serversscheme" = var.enable_internal_tls_certificates ? "https" : "http"
        }
      }


      // Deploy dashboards to Grafana
      dashboardProviders = {
        "dashboardproviders.yaml" = {
          apiVersion = 1
          providers = [
            {
              name            = "Cloudnative PostgreSQL Database Dashboard"
              orgId           = 1
              folder          = "Database Dashboards"
              type            = "file"
              disableDeletion = false
              editable        = true
              options = {
                path = "/var/lib/grafana/dashboards/psql"
              },
            },
            {
              name            = "Garage S3 Object Storage Dashboard"
              orgId           = 1
              folder          = "Object Storage Dashboards"
              type            = "file"
              disableDeletion = false
              editable        = true
              options = {
                path = "/var/lib/grafana/dashboards/garage"
              },
            },
            {
              name            = "Keycloak Identity Management Dashboard"
              orgId           = 1
              folder          = "Application Services Dashboards"
              type            = "file"
              disableDeletion = false
              editable        = true
              options = {
                path = "/var/lib/grafana/dashboards/keycloak"
              },
            },
            {
              name            = "Valkey In Memory Database Dashboard"
              orgId           = 1
              folder          = "Database Dashboards"
              type            = "file"
              disableDeletion = false
              editable        = true
              options = {
                path = "/var/lib/grafana/dashboards/valkey"
              },
            },
            {
              name            = "Cluster Level Monitoring Dashboard"
              orgId           = 1
              folder          = "Kubernetes Monitoring"
              type            = "file"
              disableDeletion = false
              editable        = true
              options = {
                path = "/var/lib/grafana/dashboards/cluster"
              },
            },
            {
              name            = "Pod Level Monitoring Dashboard"
              orgId           = 1
              folder          = "Kubernetes Monitoring"
              type            = "file"
              disableDeletion = false
              editable        = true
              options = {
                path = "/var/lib/grafana/dashboards/pod"
              },
            },
            {
              name            = "Network Level Monitoring Dashboard"
              orgId           = 1
              folder          = "Kubernetes Monitoring"
              type            = "file"
              disableDeletion = false
              editable        = true
              options = {
                path = "/var/lib/grafana/dashboards/network"
              },
            },
            {
              name            = "OpenBao Secrets Management Monitoring Dashboard"
              orgId           = 1
              folder          = "Secrets Management Monitoring"
              type            = "file"
              disableDeletion = false
              editable        = true
              options = {
                path = "/var/lib/grafana/dashboards/openbao"
              },
            }
          ]
        }
      }

      // Injecting the Dashboard JSON file into the Grafana container
      dashboards = {
        psql = {
          postgres-dashboard = {
            json = file("${path.module}/dashboards/postgresql.json")
          }
        }
        garage = {
          garage-dashboard = {
            json = file("${path.module}/dashboards/garage.json")
          }
        }
        keycloak = {
          keycloak-dashboard = {
            json = file("${path.module}/dashboards/keycloak.json")
          }
        }
        valkey = {
          valkey-dashboard = {
            json = file("${path.module}/dashboards/valkey.json")
          }
        }
        cluster = {
          cluster-dashboard = {
            json = file("${path.module}/dashboards/cluster.json")
          }
        }
        pod = {
          pod-dashboard = {
            json = file("${path.module}/dashboards/pod.json")
          }
        }
        network = {
          network-dashboard = {
            json = file("${path.module}/dashboards/network.json")
          }
        }
        openbao = {
          network-dashboard = {
            json = file("${path.module}/dashboards/openbao.json")
          }
        }
      }

      affinity = {
        nodeAffinity = {
          requiredDuringSchedulingIgnoredDuringExecution = {
            nodeSelectorTerms = [
              {
                matchExpressions = [
                  {
                    key      = "worker"
                    operator = "Exists"
                  }
                ]
              }
            ]
          }
        }
      }
    })
  ]

  depends_on = [
    helm_release.metrics,
    helm_release.logs
  ]
}
