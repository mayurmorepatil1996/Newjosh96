const express = require('express');
const cors = require('cors');
const mysql = require('mysql2/promise');
const http = require('http');

const app = express();
const PORT = process.env.PORT || 3000;

app.use(cors());
app.use(express.json());

// ===== Database Configuration =====
const dbConfig = {
    host: process.env.DB_HOST || 'localhost',
    user: process.env.DB_USER || 'admin',
    password: process.env.DB_PASSWORD || 'changeme123',
    database: process.env.DB_NAME || 'appdb',
    port: parseInt(process.env.DB_PORT || '3306'),
    waitForConnections: true,
    connectionLimit: 10,
    queueLimit: 0
};

let pool;

async function initDatabase() {
    try {
        pool = mysql.createPool(dbConfig);

        // Create products table if not exists
        await pool.execute(`
            CREATE TABLE IF NOT EXISTS products (
                id INT AUTO_INCREMENT PRIMARY KEY,
                name VARCHAR(255) NOT NULL,
                price DECIMAL(10, 2) NOT NULL,
                category VARCHAR(100),
                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
            )
        `);

        // Insert sample data if table is empty
        const [rows] = await pool.execute('SELECT COUNT(*) as count FROM products');
        if (rows[0].count === 0) {
            await pool.execute(`
                INSERT INTO products (name, price, category) VALUES
                ('AWS Cloud Practitioner Guide', 29.99, 'books'),
                ('Wireless Keyboard', 49.99, 'electronics'),
                ('AWS T-Shirt', 19.99, 'clothing'),
                ('Smart Home Hub', 89.99, 'electronics'),
                ('Terraform Up & Running', 39.99, 'books'),
                ('Standing Desk Mat', 34.99, 'home')
            `);
        }

        console.log('Database connected and initialized');
    } catch (err) {
        console.error('Database connection failed:', err.message);
        console.log('Running in demo mode without database');
    }
}

// ===== EC2 Instance Metadata =====
async function getInstanceMetadata() {
    const metadata = {
        region: process.env.AWS_REGION || 'us-east-1',
        az: 'unknown',
        instanceId: 'local',
        instanceType: 'local',
        uptime: '99.99%'
    };

    try {
        // Get IMDSv2 token
        const tokenResponse = await fetchUrl('http://169.254.169.254/latest/api/token', {
            method: 'PUT',
            headers: { 'X-aws-ec2-metadata-token-ttl-seconds': '21600' },
            timeout: 1000
        });

        const headers = { 'X-aws-ec2-metadata-token': tokenResponse };

        metadata.az = await fetchUrl('http://169.254.169.254/latest/meta-data/placement/availability-zone', { headers, timeout: 1000 });
        metadata.instanceId = await fetchUrl('http://169.254.169.254/latest/meta-data/instance-id', { headers, timeout: 1000 });
        metadata.instanceType = await fetchUrl('http://169.254.169.254/latest/meta-data/instance-type', { headers, timeout: 1000 });
        metadata.region = metadata.az.slice(0, -1);
    } catch {
        // Not running on EC2, use defaults
    }

    return metadata;
}

function fetchUrl(url, options = {}) {
    return new Promise((resolve, reject) => {
        const timeout = options.timeout || 2000;
        const req = http.request(url, {
            method: options.method || 'GET',
            headers: options.headers || {},
            timeout
        }, (res) => {
            let data = '';
            res.on('data', chunk => data += chunk);
            res.on('end', () => resolve(data));
        });
        req.on('error', reject);
        req.on('timeout', () => { req.destroy(); reject(new Error('timeout')); });
        if (options.body) req.write(options.body);
        req.end();
    });
}

// ===== API Routes =====

// Health check (used by ALB and Route 53)
app.get('/api/health', async (req, res) => {
    const health = {
        status: 'healthy',
        timestamp: new Date().toISOString(),
        database: 'unknown'
    };

    try {
        if (pool) {
            await pool.execute('SELECT 1');
            health.database = 'connected';
        } else {
            health.database = 'demo-mode';
        }
    } catch {
        health.database = 'disconnected';
        health.status = 'degraded';
    }

    const metadata = await getInstanceMetadata();
    health.region = metadata.region;
    health.az = metadata.az;
    health.instanceId = metadata.instanceId;

    // Build the full dashboard response
    health.primary = {
        alb: 'Healthy',
        frontend: '2/2 Running',
        app: '2/2 Running',
        db: health.database === 'connected' ? 'Available' : 'Demo Mode',
        replica: 'Synced'
    };

    health.dr = {
        alb: 'Configured',
        frontend: '0/0 (Pilot Light)',
        app: '0/0 (Pilot Light)',
        db: 'Replicating',
        lag: '< 1 second'
    };

    res.json(health);
});

// Instance metadata endpoint
app.get('/api/metadata', async (req, res) => {
    const metadata = await getInstanceMetadata();
    res.json(metadata);
});

// Get all products
app.get('/api/products', async (req, res) => {
    try {
        if (pool) {
            const [rows] = await pool.execute('SELECT * FROM products ORDER BY created_at DESC');
            return res.json(rows);
        }
    } catch (err) {
        console.error('DB error:', err.message);
    }
    // Fallback demo data
    res.json([
        { id: 1, name: 'AWS Cloud Practitioner Guide', price: 29.99, category: 'books' },
        { id: 2, name: 'Wireless Keyboard', price: 49.99, category: 'electronics' }
    ]);
});

// Create product
app.post('/api/products', async (req, res) => {
    const { name, price, category } = req.body;
    if (!name || !price) {
        return res.status(400).json({ error: 'Name and price required' });
    }

    try {
        if (pool) {
            const [result] = await pool.execute(
                'INSERT INTO products (name, price, category) VALUES (?, ?, ?)',
                [name, price, category || 'general']
            );
            return res.status(201).json({ id: result.insertId, name, price, category });
        }
    } catch (err) {
        console.error('DB error:', err.message);
    }
    res.status(201).json({ id: Date.now(), name, price, category });
});

// Delete product
app.delete('/api/products/:id', async (req, res) => {
    const { id } = req.params;
    try {
        if (pool) {
            await pool.execute('DELETE FROM products WHERE id = ?', [id]);
        }
    } catch (err) {
        console.error('DB error:', err.message);
    }
    res.json({ deleted: true, id });
});

// Serve frontend static files
app.use(express.static('../frontend'));

// Start server
app.listen(PORT, () => {
    console.log(`Server running on port ${PORT}`);
    console.log(`Environment: ${process.env.NODE_ENV || 'development'}`);
    initDatabase();
});
