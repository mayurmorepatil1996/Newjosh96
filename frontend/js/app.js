// ===== Configuration =====
const API_BASE = window.location.hostname === 'localhost'
    ? 'http://localhost:3000/api'
    : '/api';  // In production, ALB routes /api to backend ASG

// ===== Sample Product Data (used when backend is unavailable) =====
let products = [
    { id: 1, name: 'AWS Cloud Practitioner Guide', price: 29.99, category: 'books', created: '2026-03-16T10:00:00Z' },
    { id: 2, name: 'Wireless Keyboard', price: 49.99, category: 'electronics', created: '2026-03-16T10:05:00Z' },
    { id: 3, name: 'AWS T-Shirt', price: 19.99, category: 'clothing', created: '2026-03-16T10:10:00Z' },
    { id: 4, name: 'Smart Home Hub', price: 89.99, category: 'electronics', created: '2026-03-16T10:15:00Z' },
    { id: 5, name: 'Terraform Up & Running', price: 39.99, category: 'books', created: '2026-03-16T10:20:00Z' },
    { id: 6, name: 'Standing Desk Mat', price: 34.99, category: 'home', created: '2026-03-16T10:25:00Z' },
];

// ===== Initialize App =====
document.addEventListener('DOMContentLoaded', () => {
    loadInstanceMetadata();
    renderProducts();
    startHealthPolling();
});

// ===== Instance Metadata (fetched from backend /api/metadata) =====
async function loadInstanceMetadata() {
    try {
        const response = await fetch(`${API_BASE}/metadata`, { signal: AbortSignal.timeout(3000) });
        if (response.ok) {
            const data = await response.json();
            document.getElementById('regionDisplay').textContent = data.region || 'us-east-1';
            document.getElementById('azDisplay').textContent = data.az || 'us-east-1a';
            document.getElementById('instanceDisplay').textContent = data.instanceId || 'i-0abc123';
            document.getElementById('uptimeDisplay').textContent = data.uptime || '99.99%';
            document.getElementById('footerRegion').textContent = data.region || 'us-east-1';
        } else {
            setDemoMetadata();
        }
    } catch {
        setDemoMetadata();
    }
}

function setDemoMetadata() {
    document.getElementById('regionDisplay').textContent = 'us-east-1';
    document.getElementById('azDisplay').textContent = 'us-east-1a';
    document.getElementById('instanceDisplay').textContent = 'i-demo12345';
    document.getElementById('uptimeDisplay').textContent = '99.99%';
    document.getElementById('footerRegion').textContent = 'us-east-1 (demo)';
}

// ===== Health Check =====
async function checkHealth() {
    showToast('Running health checks...', 'success');

    try {
        const response = await fetch(`${API_BASE}/health`, { signal: AbortSignal.timeout(5000) });
        if (response.ok) {
            const data = await response.json();
            updateHealthDashboard(data);
            showToast('All systems operational!', 'success');
        } else {
            showToast('Backend returned an error - using demo data', 'error');
            updateHealthDashboard(getDemoHealth());
        }
    } catch {
        showToast('Backend unreachable - showing demo data', 'error');
        updateHealthDashboard(getDemoHealth());
    }
}

function getDemoHealth() {
    return {
        primary: { alb: 'Healthy', frontend: '2/2 Running', app: '2/2 Running', db: 'Available', replica: 'Synced' },
        dr: { alb: 'Configured', frontend: '0/0 (Pilot Light)', app: '0/0 (Pilot Light)', db: 'Replicating', lag: '< 1 second' },
        route53: { primary: 'Passing', secondary: 'Standby', active: 'us-east-1 ALB' },
        aurora: { status: 'Healthy' }
    };
}

function updateHealthDashboard(data) {
    if (data.primary) {
        document.getElementById('primaryAlb').textContent = data.primary.alb;
        document.getElementById('primaryFrontend').textContent = data.primary.frontend;
        document.getElementById('primaryApp').textContent = data.primary.app;
        document.getElementById('primaryDb').textContent = data.primary.db;
        document.getElementById('primaryReplica').textContent = data.primary.replica;
    }
    if (data.dr) {
        document.getElementById('drAlb').textContent = data.dr.alb;
        document.getElementById('drFrontend').textContent = data.dr.frontend;
        document.getElementById('drApp').textContent = data.dr.app;
        document.getElementById('drDb').textContent = data.dr.db;
        document.getElementById('drLag').textContent = data.dr.lag;
    }
}

function startHealthPolling() {
    // Poll every 30 seconds
    setInterval(async () => {
        try {
            const response = await fetch(`${API_BASE}/health`, { signal: AbortSignal.timeout(3000) });
            if (response.ok) {
                const data = await response.json();
                updateHealthDashboard(data);
            }
        } catch {
            // Silent fail for background polling
        }
    }, 30000);
}

// ===== Product CRUD Operations =====
function renderProducts() {
    const grid = document.getElementById('productGrid');
    grid.innerHTML = products.map(p => `
        <div class="product-card" id="product-${p.id}">
            <span class="category">${p.category}</span>
            <h4>${p.name}</h4>
            <div class="price">$${p.price.toFixed(2)}</div>
            <div class="meta">Added: ${new Date(p.created).toLocaleDateString()} | ID: ${p.id}</div>
            <div class="product-actions">
                <button class="btn btn-sm btn-primary" onclick="editProduct(${p.id})">Edit</button>
                <button class="btn btn-sm btn-danger" onclick="deleteProduct(${p.id})">Delete</button>
            </div>
        </div>
    `).join('');
}

async function addProduct(event) {
    event.preventDefault();

    const name = document.getElementById('prodName').value;
    const price = parseFloat(document.getElementById('prodPrice').value);
    const category = document.getElementById('prodCategory').value;

    const newProduct = {
        id: Date.now(),
        name,
        price,
        category,
        created: new Date().toISOString()
    };

    // Try backend first
    try {
        const response = await fetch(`${API_BASE}/products`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify(newProduct),
            signal: AbortSignal.timeout(3000)
        });
        if (response.ok) {
            const saved = await response.json();
            products.push(saved);
        } else {
            products.push(newProduct);
        }
    } catch {
        products.push(newProduct);
    }

    renderProducts();
    showToast(`Product "${name}" added successfully!`, 'success');

    // Reset form
    document.getElementById('productForm').reset();
}

async function deleteProduct(id) {
    try {
        await fetch(`${API_BASE}/products/${id}`, {
            method: 'DELETE',
            signal: AbortSignal.timeout(3000)
        });
    } catch {
        // Continue with local delete
    }

    products = products.filter(p => p.id !== id);
    renderProducts();
    showToast('Product deleted', 'success');
}

function editProduct(id) {
    const product = products.find(p => p.id === id);
    if (!product) return;

    const newName = prompt('Edit product name:', product.name);
    if (newName && newName !== product.name) {
        product.name = newName;
        renderProducts();
        showToast('Product updated!', 'success');
    }
}

// ===== Utility Functions =====
function showToast(message, type = 'success') {
    const toast = document.getElementById('toast');
    const toastMsg = document.getElementById('toastMessage');
    toastMsg.textContent = message;
    toast.className = `toast ${type}`;
    setTimeout(() => {
        toast.className = 'toast hidden';
    }, 3000);
}

function scrollTo(sectionId) {
    document.getElementById(sectionId).scrollIntoView({ behavior: 'smooth' });
}
