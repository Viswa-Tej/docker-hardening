# Docker Container Hardening Lab

> Week 2, Day 4 — DevSecOps daily project  
> Non-root container, read-only filesystem, capability dropping, security headers

![Security Scan](https://github.com/YOUR_USERNAME/docker-hardening/actions/workflows/security-scan.yml/badge.svg)

## What this project demonstrates

Side-by-side comparison of an **insecure** nginx container vs a **hardened** nginx container.
Every security control is documented with the exact reason it matters.

---

## The 10 hardening controls applied

| # | Control | Insecure | Secure | Why it matters |
|---|---------|----------|--------|----------------|
| 1 | Non-root user | root | appuser | Root exploitation = full container control |
| 2 | Pinned image version | :latest | :1.27.0-alpine | :latest is unpredictable, can change overnight |
| 3 | Read-only filesystem | No | Yes | Attacker cannot write malware, modify files |
| 4 | Dropped capabilities | None dropped | ALL dropped | Default 14 caps include dangerous permissions |
| 5 | No-new-privileges | No | Yes | Blocks privilege escalation exploits |
| 6 | Security headers | None | 6 headers | Prevents XSS, clickjacking, MIME sniffing |
| 7 | Unprivileged port | 80 (needs root) | 8080 (no root) | Port <1024 requires root — unnecessary risk |
| 8 | Server version hidden | Exposed | Hidden | Version info helps attackers target known CVEs |
| 9 | Resource limits | None | 0.5 CPU / 64MB | Prevents resource exhaustion / DoS |
| 10 | Healthcheck | None | wget /health | Docker can detect and restart unhealthy containers |

---

## Project structure

```
docker-hardening/
├── insecure/
│   ├── Dockerfile          # bad practices — intentionally insecure
│   └── index.html
├── secure/
│   ├── Dockerfile          # hardened — all 10 controls applied
│   ├── nginx.conf          # security headers, version hiding, restricted methods
│   └── index.html
├── docker-compose.yml      # runs both side by side for easy comparison
├── analyse.sh              # automated security comparison script
└── .github/workflows/
    └── security-scan.yml   # Trivy CVE scan + non-root check on every push
```

---

## Quick start

### Run both containers side by side

```bash
git clone https://github.com/YOUR_USERNAME/docker-hardening
cd docker-hardening

docker compose up --build
```

Open in browser:
- Insecure → http://localhost:8081
- Secure   → http://localhost:8080

### Run the automated comparison report

```bash
chmod +x analyse.sh
./analyse.sh
```

Expected output:

```
[1/5] Building images...
[2/5] Image size comparison
  Insecure image : ~187 MB
  Secure image   : ~12 MB

[3/5] Checking which user each container runs as
  Insecure container user : root    <-- DANGEROUS
  Secure container user   : appuser <-- SAFE

[4/5] Checking HTTP security headers
  PRESENT  X-Content-Type-Options
  PRESENT  X-Frame-Options
  PRESENT  X-XSS-Protection
  PRESENT  Content-Security-Policy
  HIDDEN   Server version not exposed

[5/5] Trivy vulnerability scan
  Insecure image HIGH/CRITICAL CVEs : 12
  Secure image HIGH/CRITICAL CVEs   : 0
```

---

## Detailed explanation of each control

### 1. Non-root user

```dockerfile
RUN addgroup -S appgroup && adduser -S appuser -G appgroup
USER appuser
```

By default, processes inside containers run as `root` (UID 0).
If an attacker exploits a vulnerability in nginx, they get a root shell inside the container.
With a non-root user: same exploit gives them a shell with no permissions — cannot read `/etc/shadow`,
cannot install packages, cannot make privileged system calls.

**Test it yourself:**
```bash
docker run --rm nginx:latest whoami        # outputs: root
docker run --rm nginx-secure:local whoami  # outputs: appuser
```

### 2. Pinned image version

```dockerfile
FROM nginx:1.27.0-alpine   # GOOD — exact version, reproducible
FROM nginx:latest           # BAD  — could change tomorrow, unknown content
```

`:latest` is a moving target. A new `nginx:latest` could introduce breaking changes or new CVEs.
Pinning to `1.27.0` means your build is **reproducible** — same result every time, anywhere.

### 3. Read-only filesystem

```yaml
# docker-compose.yml
read_only: true
tmpfs:
  - /var/cache/nginx
  - /var/run
  - /var/log/nginx
```

The container's filesystem is mounted read-only. An attacker who gets code execution cannot:
- Write a persistence backdoor
- Modify configuration files
- Drop malware binaries

The `tmpfs` mounts give nginx the only writable locations it actually needs (cache, PID, logs),
all in memory and wiped on container stop.

### 4. Dropped Linux capabilities

```yaml
cap_drop:
  - ALL
```

Linux capabilities break root's powers into ~40 individual permissions.
Docker gives containers 14 by default including `NET_RAW` (craft raw packets),
`SYS_CHROOT`, `SETUID`. We drop all of them.
nginx on port 8080 needs exactly zero capabilities to serve static HTML.

**Check what capabilities a running container has:**
```bash
docker run --rm --cap-drop=ALL nginx-secure:local cat /proc/1/status | grep Cap
```

### 5. No-new-privileges

```yaml
security_opt:
  - no-new-privileges:true
```

Prevents the process from gaining more privileges via `setuid` binaries or kernel exploits.
Even if a vulnerable SUID binary exists in the image, it cannot be used to escalate privileges.

### 6. Security headers

Set in `nginx.conf`:

```nginx
add_header X-Content-Type-Options  "nosniff"    always;  # no MIME sniffing
add_header X-Frame-Options         "DENY"        always;  # no clickjacking
add_header X-XSS-Protection        "1; mode=block" always; # XSS filter
add_header Content-Security-Policy "default-src 'self'" always;
server_tokens off;   # hide nginx version
```

**Verify with curl:**
```bash
curl -s -I http://localhost:8080/ | grep -E "X-|Content-Security|Server:"
```

---

## GitHub Actions pipeline

On every push, the pipeline:
1. Builds both images
2. Runs Trivy CVE scan on both (insecure scan is informational, secure scan fails on CRITICAL)
3. Verifies the secure image does not run as root
4. Compares image sizes
5. Outputs a summary report in the Actions tab

---

## What I learned

- Running containers as root is the most common and most dangerous Docker misconfiguration
- Linux capabilities give attackers leverage even without escaping the container
- Read-only filesystems are one of the strongest container defences and cost nothing
- Security headers are free to add and prevent entire classes of web attacks
- Pinning image versions is essential for reproducible, auditable builds
- Image size directly correlates with attack surface — alpine images have fewer packages = fewer CVEs
