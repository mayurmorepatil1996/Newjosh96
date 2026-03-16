#!/bin/bash
set -euo pipefail

# ===== Frontend Server User Data Script =====
# This runs on first boot of frontend EC2 instances
# Installs Nginx and deploys the static frontend files

echo ">>> Starting frontend server setup..."

# Update system
yum update -y

# Install Nginx
yum install -y nginx

# Create web directory
mkdir -p /usr/share/nginx/html/css
mkdir -p /usr/share/nginx/html/js

# Download frontend files from S3 (or use inline for demo)
# In production: aws s3 sync s3://your-bucket/frontend/ /usr/share/nginx/html/

# ===== Deploy frontend index.html =====
cat > /usr/share/nginx/html/index.html << 'HTMLEOF'
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>AWS Pilot Light DR App</title>
    <link rel="stylesheet" href="css/style.css">
</head>
<body>
    <nav class="navbar">
        <div class="container">
            <div class="nav-brand">CloudApp DR</div>
            <div class="nav-actions">
                <span id="serverInfo" style="color: #ff9900; font-size: 12px;"></span>
            </div>
        </div>
    </nav>
    <section class="hero">
        <div class="container">
            <h1>Pilot Light DR Application</h1>
            <p>Multi-region deployment with Aurora Global Database</p>
            <div class="hero-stats" id="stats">Loading server info...</div>
        </div>
    </section>
    <section class="products-section">
        <div class="container">
            <h2>Products</h2>
            <div id="productGrid">Loading products...</div>
        </div>
    </section>
    <script src="js/app.js"></script>
</body>
</html>
HTMLEOF

# ===== Deploy CSS =====
cat > /usr/share/nginx/html/css/style.css << 'CSSEOF'
* { margin: 0; padding: 0; box-sizing: border-box; }
body { font-family: -apple-system, sans-serif; background: #f5f5f5; }
.container { max-width: 1100px; margin: 0 auto; padding: 0 20px; }
.navbar { background: #232f3e; padding: 14px 0; color: white; }
.navbar .container { display: flex; justify-content: space-between; align-items: center; }
.nav-brand { font-size: 20px; font-weight: 700; }
.hero { background: linear-gradient(135deg, #232f3e, #37475a); color: white; padding: 60px 0; text-align: center; }
.hero h1 { font-size: 36px; margin-bottom: 10px; }
.hero p { color: #aaa; font-size: 18px; margin-bottom: 30px; }
.hero-stats { background: rgba(255,255,255,0.1); border-radius: 10px; padding: 20px; display: grid; grid-template-columns: repeat(3, 1fr); gap: 20px; max-width: 600px; margin: 0 auto; }
.stat-item { text-align: center; }
.stat-value { display: block; font-size: 18px; font-weight: 700; color: #ff9900; }
.stat-label { font-size: 11px; color: #888; text-transform: uppercase; }
.products-section { padding: 40px 0; }
.products-section h2 { text-align: center; margin-bottom: 20px; font-size: 24px; }
#productGrid { display: grid; grid-template-columns: repeat(auto-fill, minmax(250px, 1fr)); gap: 16px; }
.product-card { background: white; border-radius: 8px; padding: 16px; box-shadow: 0 2px 6px rgba(0,0,0,0.08); }
.product-card h4 { margin-bottom: 8px; }
.product-card .price { font-size: 20px; font-weight: 700; color: #ec7211; }
CSSEOF

# ===== Deploy JS =====
cat > /usr/share/nginx/html/js/app.js << 'JSEOF'
const API = '/api';

async function init() {
    // Load server metadata
    try {
        const res = await fetch(API + '/metadata');
        const data = await res.json();
        document.getElementById('stats').innerHTML =
            '<div class="stat-item"><span class="stat-value">' + (data.region || 'unknown') + '</span><span class="stat-label">Region</span></div>' +
            '<div class="stat-item"><span class="stat-value">' + (data.az || 'unknown') + '</span><span class="stat-label">AZ</span></div>' +
            '<div class="stat-item"><span class="stat-value">' + (data.instanceId || 'unknown') + '</span><span class="stat-label">Instance</span></div>';
        document.getElementById('serverInfo').textContent = 'Served from: ' + (data.region || 'unknown');
    } catch {
        document.getElementById('stats').textContent = 'Could not load server info';
    }

    // Load products
    try {
        const res = await fetch(API + '/products');
        const products = await res.json();
        document.getElementById('productGrid').innerHTML = products.map(function(p) {
            return '<div class="product-card"><h4>' + p.name + '</h4><div class="price">$' + Number(p.price).toFixed(2) + '</div></div>';
        }).join('');
    } catch {
        document.getElementById('productGrid').textContent = 'Could not load products';
    }
}

document.addEventListener('DOMContentLoaded', init);
JSEOF

# ===== Configure Nginx as reverse proxy =====
cat > /etc/nginx/conf.d/app.conf << 'NGINXEOF'
server {
    listen ${app_port};
    server_name _;

    root /usr/share/nginx/html;
    index index.html;

    # Serve static frontend files
    location / {
        try_files $uri $uri/ /index.html;
    }

    # Proxy API requests to backend app servers (via internal ALB or direct)
    location /api/ {
        proxy_pass http://localhost:3000;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }

    # Health check endpoint for ALB
    location /health {
        return 200 'OK';
        add_header Content-Type text/plain;
    }
}
NGINXEOF

# Remove default config
rm -f /etc/nginx/conf.d/default.conf 2>/dev/null || true

# Start and enable Nginx
systemctl enable nginx
systemctl start nginx

echo ">>> Frontend server setup complete!"
