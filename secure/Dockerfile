# ── Stage 1: builder ──────────────────────────────────────────────
FROM nginx:1.27.0-alpine AS builder
COPY index.html /usr/share/nginx/html/index.html
COPY nginx.conf /etc/nginx/nginx.conf

# ── Stage 2: hardened runtime ─────────────────────────────────────
FROM nginx:1.27.0-alpine

# HARDENING 1: create non-root user
RUN addgroup -S appgroup && adduser -S appuser -G appgroup

# copy assets
COPY --from=builder /usr/share/nginx/html /usr/share/nginx/html
COPY --from=builder /etc/nginx/nginx.conf /etc/nginx/nginx.conf

# HARDENING 2: set correct ownership on every path nginx touches at runtime
RUN mkdir -p \
        /var/cache/nginx/client_temp \
        /var/cache/nginx/proxy_temp \
        /var/cache/nginx/fastcgi_temp \
        /var/cache/nginx/uwsgi_temp \
        /var/cache/nginx/scgi_temp \
        /var/run \
        /var/log/nginx \
    && chown -R appuser:appgroup \
             /var/cache/nginx \
             /var/run \
             /var/log/nginx \
             /usr/share/nginx/html \
    && chmod 755 /var/run /var/cache/nginx /var/log/nginx

# HARDENING 3: switch to non-root user
USER appuser

# HARDENING 4: unprivileged port — no root needed above 1024
EXPOSE 8080

# HARDENING 5: override inherited ENTRYPOINT from base image
ENTRYPOINT []

# HARDENING 6: healthcheck
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD wget --no-verbose --tries=1 --spider http://localhost:8080/ || exit 1

# HARDENING 7: exec form — proper SIGTERM signal handling
CMD ["nginx", "-g", "daemon off;"]
