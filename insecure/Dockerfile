FROM nginx:latest

# BAD: running as root (nginx default)
# BAD: :latest tag — unpredictable builds
# BAD: read-write filesystem
# BAD: no healthcheck
# BAD: no capability dropping
# BAD: image contains unnecessary tools (curl, bash, etc.)

COPY index.html /usr/share/nginx/html/index.html

EXPOSE 80
