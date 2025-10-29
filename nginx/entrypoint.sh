#!/bin/sh
# Nginx Configuration Generator for Blue/Green Deployment
# This script runs BEFORE Nginx starts and creates the config file

set -e  # Exit on any error

echo "========================================="
echo "Nginx Blue/Green Configuration Generator"
echo "========================================="
echo "Active Pool: ${ACTIVE_POOL}"
echo "Port: ${PORT}"
echo "Timestamp: $(date)"
echo "========================================="

# Determine which pool is backup (opposite of active)
if [ "${ACTIVE_POOL}" = "blue" ]; then
    PRIMARY_POOL="blue"
    BACKUP_POOL="green"
    echo "✓ Primary: app_blue"
    echo "✓ Backup: app_green"
elif [ "${ACTIVE_POOL}" = "green" ]; then
    PRIMARY_POOL="green"
    BACKUP_POOL="blue"
    echo "✓ Primary: app_green"
    echo "✓ Backup: app_blue"
else
    echo "❌ ERROR: ACTIVE_POOL must be 'blue' or 'green'"
    echo "   Current value: ${ACTIVE_POOL}"
    exit 1
fi

echo ""
echo "Generating /etc/nginx/conf.d/default.conf..."

# Generate the Nginx configuration file
# Note: Use \$ to escape dollar signs so they're literal in Nginx config
cat > /etc/nginx/conf.d/default.conf <<EOF
# Auto-generated Nginx Configuration
# Generated at: $(date)
# Active Pool: ${PRIMARY_POOL}
# Backup Pool: ${BACKUP_POOL}

# Upstream block defines the backend servers
upstream backend {
    # Primary server - receives all traffic when healthy
    server app_${PRIMARY_POOL}:${PORT} max_fails=2 fail_timeout=5s;
    
    # Backup server - only used when primary fails
    # The 'backup' directive is key for auto-failover
    server app_${BACKUP_POOL}:${PORT} backup max_fails=2 fail_timeout=5s;
}

server {
    listen 80;
    server_name localhost;

    # === CRITICAL TIMEOUT SETTINGS FOR FAST FAILOVER ===
    # These tight timeouts ensure failures are detected quickly
    proxy_connect_timeout 2s;   # Max time to establish connection
    proxy_send_timeout 2s;      # Max time to send request to upstream
    proxy_read_timeout 2s;      # Max time to receive response

    # === RETRY POLICY ===
    # Define what triggers a retry to the backup server
    # When primary fails with any of these, Nginx immediately tries backup
    proxy_next_upstream error timeout http_500 http_502 http_503 http_504;
    proxy_next_upstream_tries 3;      # Maximum retry attempts
    proxy_next_upstream_timeout 8s;   # Total time for all retries (must be <10s)

    # Root location - handles all requests
    location / {
        proxy_pass http://backend;
        
        # Forward original client information
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;

        # === CRITICAL: FORWARD APPLICATION HEADERS ===
        # The apps return X-App-Pool and X-Release-Id headers
        # We must pass these through to the client
        # \$upstream_http_* variables capture headers from the backend
        add_header X-App-Pool \$upstream_http_x_app_pool always;
        add_header X-Release-Id \$upstream_http_x_release_id always;
        
        # Disable response buffering for faster failover
        proxy_buffering off;
    }

    # Health check endpoint
    location /healthz {
        proxy_pass http://backend/healthz;
        proxy_set_header Host \$host;
        
        # Same tight timeouts
        proxy_connect_timeout 2s;
        proxy_read_timeout 2s;
        proxy_next_upstream error timeout http_500 http_502 http_503 http_504;
    }

    # Version endpoint (main test endpoint)
    location /version {
        proxy_pass http://backend/version;
        proxy_set_header Host \$host;
        
        # Forward app headers
        add_header X-App-Pool \$upstream_http_x_app_pool always;
        add_header X-Release-Id \$upstream_http_x_release_id always;
        
        # Same failover behavior
        proxy_connect_timeout 2s;
        proxy_read_timeout 2s;
        proxy_next_upstream error timeout http_500 http_502 http_503 http_504;
        proxy_buffering off;
    }

    # Chaos endpoints (for testing)
    location /chaos/ {
        proxy_pass http://backend;
        proxy_set_header Host \$host;
        
        # Even chaos endpoints should fail over
        proxy_connect_timeout 2s;
        proxy_read_timeout 2s;
        proxy_next_upstream error timeout http_500 http_502 http_503 http_504;
    }
}
EOF

echo "✅ Configuration file generated successfully!"
echo ""
echo "========================================="
echo "Generated Configuration Preview:"
echo "========================================="
cat /etc/nginx/conf.d/default.conf
echo "========================================="
echo ""

# Validate the configuration before starting Nginx
echo "Validating Nginx configuration..."
nginx -t

if [ $? -eq 0 ]; then
    echo "✅ Nginx configuration is VALID!"
    echo "========================================="
else
    echo "❌ Nginx configuration is INVALID!"
    echo "Please check the configuration above."
    exit 1
fi