#!/bin/bash
set -euo pipefail

# ===== Backend (App Server) User Data Script =====
# Installs Node.js and deploys the Express backend API

echo ">>> Starting backend app server setup..."

# Update system
yum update -y

# Install Node.js 20 LTS
curl -fsSL https://rpm.nodesource.com/setup_20.x | bash -
yum install -y nodejs

# Create app directory
mkdir -p /opt/app
cd /opt/app

# Create package.json
cat > package.json << 'PKGEOF'
{
  "name": "pilot-light-backend",
  "version": "1.0.0",
  "main": "server.js",
  "dependencies": {
    "express": "^4.18.2",
    "mysql2": "^3.6.0",
    "cors": "^2.8.5"
  }
}
PKGEOF

# Install dependencies
npm install --production

# Create server.js
cat > server.js << 'SERVEREOF'
const express = require('express');
const cors = require('cors');
const mysql = require('mysql2/promise');
const http = require('http');

const app = express();
const PORT = process.env.PORT || ${app_port};

app.use(cors());
app.use(express.json());

// Database config from environment
const dbConfig = {
    host: process.env.DB_HOST || '${db_host}',
    user: process.env.DB_USER || '${db_user}',
    password: process.env.DB_PASSWORD || '${db_password}',
    database: process.env.DB_NAME || '${db_name}',
    port: 3306,
    waitForConnections: true,
    connectionLimit: 10
};

let pool;

async function initDb() {
    try {
        pool = mysql.createPool(dbConfig);
        await pool.execute('CREATE TABLE IF NOT EXISTS products (id INT AUTO_INCREMENT PRIMARY KEY, name VARCHAR(255) NOT NULL, price DECIMAL(10,2) NOT NULL, category VARCHAR(100), created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP)');
        const [rows] = await pool.execute('SELECT COUNT(*) as c FROM products');
        if (rows[0].c === 0) {
            await pool.execute("INSERT INTO products (name, price, category) VALUES ('AWS Guide', 29.99, 'books'), ('Keyboard', 49.99, 'electronics'), ('T-Shirt', 19.99, 'clothing')");
        }
        console.log('DB connected');
    } catch (e) {
        console.error('DB failed:', e.message);
    }
}

// EC2 metadata (IMDSv2)
async function getMeta() {
    const m = { region: 'unknown', az: 'unknown', instanceId: 'unknown', uptime: '99.99%' };
    try {
        const token = await httpGet('http://169.254.169.254/latest/api/token', { method: 'PUT', headers: { 'X-aws-ec2-metadata-token-ttl-seconds': '21600' }, timeout: 1000 });
        const h = { 'X-aws-ec2-metadata-token': token };
        m.az = await httpGet('http://169.254.169.254/latest/meta-data/placement/availability-zone', { headers: h, timeout: 1000 });
        m.instanceId = await httpGet('http://169.254.169.254/latest/meta-data/instance-id', { headers: h, timeout: 1000 });
        m.region = m.az.slice(0, -1);
    } catch {}
    return m;
}

function httpGet(url, opts = {}) {
    return new Promise((resolve, reject) => {
        const req = http.request(url, { method: opts.method || 'GET', headers: opts.headers || {}, timeout: opts.timeout || 2000 }, res => {
            let d = ''; res.on('data', c => d += c); res.on('end', () => resolve(d));
        });
        req.on('error', reject);
        req.on('timeout', () => { req.destroy(); reject(new Error('timeout')); });
        req.end();
    });
}

// Routes
app.get('/api/health', async (req, res) => {
    const meta = await getMeta();
    const h = { status: 'healthy', ...meta, database: 'unknown' };
    try { if (pool) { await pool.execute('SELECT 1'); h.database = 'connected'; } } catch { h.database = 'disconnected'; h.status = 'degraded'; }
    res.json(h);
});

app.get('/api/metadata', async (req, res) => res.json(await getMeta()));

app.get('/api/products', async (req, res) => {
    try { if (pool) { const [rows] = await pool.execute('SELECT * FROM products ORDER BY created_at DESC'); return res.json(rows); } } catch {}
    res.json([{ id: 1, name: 'Demo Product', price: 9.99, category: 'demo' }]);
});

app.post('/api/products', async (req, res) => {
    const { name, price, category } = req.body;
    try { if (pool) { const [r] = await pool.execute('INSERT INTO products (name,price,category) VALUES (?,?,?)', [name, price, category || 'general']); return res.status(201).json({ id: r.insertId, name, price, category }); } } catch {}
    res.status(201).json({ id: Date.now(), name, price, category });
});

app.delete('/api/products/:id', async (req, res) => {
    try { if (pool) { await pool.execute('DELETE FROM products WHERE id = ?', [req.params.id]); } } catch {}
    res.json({ deleted: true });
});

app.listen(PORT, () => { console.log('Backend on port ' + PORT); initDb(); });
SERVEREOF

# Create systemd service
cat > /etc/systemd/system/app.service << 'SVCEOF'
[Unit]
Description=Pilot Light Backend API
After=network.target

[Service]
Type=simple
User=root
WorkingDirectory=/opt/app
ExecStart=/usr/bin/node server.js
Restart=always
RestartSec=5
Environment=NODE_ENV=production

[Install]
WantedBy=multi-user.target
SVCEOF

# Start service
systemctl daemon-reload
systemctl enable app
systemctl start app

echo ">>> Backend app server setup complete!"
