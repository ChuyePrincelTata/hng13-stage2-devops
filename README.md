# Blue/Green Deployment with Nginx Auto-Failover

## 📋 Overview

This project implements a **Blue/Green deployment** strategy with **automatic failover** using Nginx as a reverse proxy. When the active application pool fails, Nginx seamlessly switches to the backup pool with **zero client-facing errors**.

### Key Features
- ✅ **Automatic Failover**: Nginx detects failures and switches within 2-5 seconds
- ✅ **Zero Downtime**: Clients receive 200 OK responses even during failover
- ✅ **Health-Based Routing**: Uses tight timeouts and intelligent retry policies
- ✅ **Header Preservation**: Forwards `X-App-Pool` and `X-Release-Id` headers
- ✅ **Parameterized Configuration**: All settings controlled via `.env` file

---

## 🏗️ Architecture

```
Client Request (localhost:8080)
         ↓
    Nginx Proxy
    (Auto-Failover)
      ↙     ↘
   Blue    Green
  (8081)   (8082)
```

### How Failover Works

1. **Normal State**: All traffic → Blue (primary)
2. **Blue Fails**: Returns 500 error or times out
3. **Nginx Detects**: Within 2 seconds (tight timeout)
4. **Auto-Switch**: Nginx retries the same request on Green
5. **Client Response**: Gets 200 OK (never sees the failure)

---

## 🚀 Quick Start

### Prerequisites

- Docker (v20.10+)
- Docker Compose (v2.0+)
- Pre-built Blue and Green Docker images

### Installation

1. **Clone the repository**:
   ```bash
   git clone <your-repo-url>
   cd <your-repo-name>
   ```

2. **Configure environment variables**:
   ```bash
   cp .env.example .env
   ```

3. **Edit `.env` with your image URLs**:
   ```bash
   BLUE_IMAGE=<your-blue-image-url>
   GREEN_IMAGE=<your-green-image-url>
   ACTIVE_POOL=blue
   RELEASE_ID_BLUE=blue-v1.0.0
   RELEASE_ID_GREEN=green-v1.0.0
   PORT=3000
   ```

4. **Start the services**:
   ```bash
   docker-compose up -d
   ```

5. **Verify deployment**:
   ```bash
   docker-compose ps
   ```

   You should see:
   ```
   NAME           STATUS   PORTS
   app_blue       Up       0.0.0.0:8081->3000/tcp
   app_green      Up       0.0.0.0:8082->3000/tcp
   nginx_proxy    Up       0.0.0.0:8080->80/tcp
   ```

---

## 🧪 Testing the Deployment

### Test 1: Normal Operation (Blue Active)

```bash
curl -i http://localhost:8080/version
```

**Expected Response**:
```
HTTP/1.1 200 OK
X-App-Pool: blue
X-Release-Id: blue-v1.0.0

{"pool":"blue","release":"blue-v1.0.0"}
```

### Test 2: Automatic Failover

#### Step 2.1: Induce Failure on Blue
```bash
curl -X POST http://localhost:8081/chaos/start?mode=error
```

**What this does**: Makes Blue return 500 errors

#### Step 2.2: Verify Traffic Switches to Green
```bash
curl -i http://localhost:8080/version
```

**Expected Response**:
```
HTTP/1.1 200 OK
X-App-Pool: green
X-Release-Id: green-v1.0.0

{"pool":"green","release":"green-v1.0.0"}
```

✅ **Success!** Even though Blue is broken, you got a 200 response from Green.

#### Step 2.3: Test Continuous Requests (Zero Failures)
```bash
# Run 20 consecutive requests
for i in {1..20}; do 
  curl -s -o /dev/null -w "Request $i: %{http_code}\n" http://localhost:8080/version
  sleep 0.5
done
```

**Expected Result**: All requests should return `200` (no 500s or timeouts)

#### Step 2.4: Restore Blue
```bash
curl -X POST http://localhost:8081/chaos/stop
```

---

## 📊 Endpoints

### Public Endpoint (via Nginx)
- **Base URL**: `http://localhost:8080`
- **`GET /version`**: Returns app pool and release information
- **`GET /healthz`**: Health check endpoint

### Direct App Access (for testing)
- **Blue Direct**: `http://localhost:8081`
- **Green Direct**: `http://localhost:8082`

### Chaos Endpoints (for failover testing)
- **`POST http://localhost:8081/chaos/start?mode=error`**: Make Blue return 500 errors
- **`POST http://localhost:8081/chaos/start?mode=timeout`**: Make Blue timeout
- **`POST http://localhost:8081/chaos/stop`**: Stop chaos, restore Blue

---

## ⚙️ Configuration

### Environment Variables (`.env`)

| Variable | Description | Example |
|----------|-------------|---------|
| `BLUE_IMAGE` | Docker image for Blue instance | `registry.com/app:blue` |
| `GREEN_IMAGE` | Docker image for Green instance | `registry.com/app:green` |
| `ACTIVE_POOL` | Which pool is primary (`blue` or `green`) | `blue` |
| `RELEASE_ID_BLUE` | Release identifier for Blue | `blue-v1.0.0` |
| `RELEASE_ID_GREEN` | Release identifier for Green | `green-v1.0.0` |
| `PORT` | Internal app port | `3000` |

### Nginx Failover Settings

The following settings control failover behavior (in `nginx/entrypoint.sh`):

```nginx
proxy_connect_timeout 2s;      # Connection timeout
proxy_read_timeout 2s;         # Response timeout
max_fails=2;                   # Failures before marking down
fail_timeout=5s;               # Recovery check interval
proxy_next_upstream_tries 3;   # Max retry attempts
proxy_next_upstream_timeout 8s; # Total retry time limit
```

**Why these values?**
- **2s timeouts**: Fast failure detection (task requires <10s total)
- **max_fails=2**: Quick health changes after 2 consecutive failures
- **fail_timeout=5s**: Frequent health checks for recovery
- **Total time**: `2s × 3 retries = 6s` (well under 10s limit)

---

## 🔄 Manual Pool Switching

To manually switch from Blue to Green (or vice versa):

### Method 1: Update .env and Restart

1. Edit `.env`:
   ```bash
   ACTIVE_POOL=green  # Change to green
   ```

2. Restart Nginx:
   ```bash
   docker-compose restart nginx
   ```

### Method 2: Hot Reload (No Downtime)

1. Edit `.env`:
   ```bash
   ACTIVE_POOL=green
   ```

2. Regenerate config and reload:
   ```bash
   docker-compose exec nginx sh /docker-entrypoint.d/40-generate-config.sh
   docker-compose exec nginx nginx -s reload
   ```

---

## 🐛 Troubleshooting

### Issue: Services won't start

**Check logs**:
```bash
docker-compose logs nginx
docker-compose logs app_blue
docker-compose logs app_green
```

**Common fixes**:
- Verify image URLs in `.env` are correct
- Check ports 8080, 8081, 8082 aren't already in use
- Ensure Docker daemon is running

### Issue: Failover not working

**Diagnosis**:
```bash
# Check if Blue is actually failing
curl http://localhost:8081/version

# Check Nginx config
docker-compose exec nginx cat /etc/nginx/conf.d/default.conf

# Check Nginx error logs
docker-compose logs nginx | grep error
```

**Common fixes**:
- Verify `proxy_next_upstream` includes `error timeout http_500`
- Confirm both apps are healthy: `curl http://localhost:8081/healthz`
- Check timeout settings aren't too generous

### Issue: Headers not forwarding

**Check**:
```bash
curl -i http://localhost:8080/version | grep X-App-Pool
```

**Fix**: Verify Nginx config has:
```nginx
add_header X-App-Pool $upstream_http_x_app_pool always;
add_header X-Release-Id $upstream_http_x_release_id always;
```

### Issue: Getting 502 Bad Gateway

**Causes**:
- Both Blue and Green are down
- Apps haven't finished starting (wait 10-15 seconds)
- Network connectivity issue between Nginx and apps

**Fix**:
```bash
# Restart everything
docker-compose down
docker-compose up -d

# Wait for health checks
sleep 15

# Test again
curl http://localhost:8080/version
```

---

## 🗂️ Project Structure

```
.
├── docker-compose.yml       # Service orchestration
├── .env                     # Environment configuration (gitignored)
├── .env.example             # Environment template
├── nginx/
│   └── entrypoint.sh        # Dynamic config generator
├── README.md                # This file
└── DECISION.md              # Implementation decisions (optional)
```

---

## 🔬 How It Works: Deep Dive

### 1. Startup Sequence

```
docker-compose up
    ↓
Start app_blue & app_green
    ↓
Start nginx (depends_on apps)
    ↓
Run entrypoint.sh
    ↓
Generate /etc/nginx/conf.d/default.conf
    ↓
Start Nginx with generated config
```

### 2. Request Flow (Normal)

```
Client → localhost:8080
    ↓
Nginx (proxy_pass http://backend)
    ↓
Backend upstream → app_blue:3000 (primary)
    ↓
Blue returns: X-App-Pool: blue, X-Release-Id: blue-v1.0.0
    ↓
Nginx forwards headers → Client
```

### 3. Request Flow (Failover)

```
Client → localhost:8080
    ↓
Nginx → app_blue:3000
    ↓
Blue times out (2s) or returns 500
    ↓
Nginx checks proxy_next_upstream rules
    ↓
Matches: error/timeout/http_500 ✓
    ↓
Nginx retries → app_green:3000 (backup)
    ↓
Green returns 200 OK
    ↓
Client receives 200 OK (never knew Blue failed!)
```

### 4. Health Management

Nginx marks servers as "down" when:
- `max_fails=2`: 2 consecutive failures occur
- Within `fail_timeout=5s`: In a 5-second window

Nginx marks servers as "up" when:
- `fail_timeout` expires (5s later)
- Next request succeeds

---

## ✅ Success Criteria

Your deployment meets the requirements if:

- [x] All traffic goes to Blue when both are healthy
- [x] Automatic switch to Green when Blue fails
- [x] Zero 5xx/timeout errors during failover
- [x] `X-App-Pool` and `X-Release-Id` headers correctly forwarded
- [x] Failover completes within 10 seconds
- [x] ≥95% of requests go to Green after Blue fails

---

## 📝 Additional Notes

### Why This Design?

1. **Backup Directive**: The `backup` keyword ensures Green only receives traffic when Blue is down (not load-balanced)

2. **Tight Timeouts**: 2-second timeouts ensure fast failure detection without causing unnecessary retries

3. **Retry Policy**: `proxy_next_upstream` ensures failed requests are retried on backup within the same client request

4. **Header Forwarding**: Using `$upstream_http_*` variables preserves app-generated headers

### Performance Considerations

- **Failover Speed**: ~2-5 seconds from failure to full switch
- **Request Overhead**: Minimal (<1ms) when primary is healthy
- **Recovery Time**: 5 seconds after primary recovers

---

## 🛑 Stopping the Services

```bash
# Stop and remove containers
docker-compose down

# Stop and remove with volumes
docker-compose down -v
```

---

## 📄 License

MIT

---

## 🤝 Support

For issues or questions:
1. Check the Troubleshooting section above
2. Review Nginx logs: `docker-compose logs nginx`
3. Verify configuration: `docker-compose exec nginx cat /etc/nginx/conf.d/default.conf`

---

**Built with ❤️ for DevOps Stage 2 Challenge**