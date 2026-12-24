FROM nginx:1.27.3-alpine-slim

ARG BUILD_SHA=dev

LABEL org.opencontainers.image.title="devops-intern-final" \
      org.opencontainers.image.description="Containerised NGINX application for DevOps Intern Final Assessment" \
      org.opencontainers.image.source="https://github.com/Derojuu/devops-intern-final" \
      org.opencontainers.image.revision="${BUILD_SHA}"

COPY nginx.conf /etc/nginx/nginx.conf
COPY index.html /usr/share/nginx/html/index.html

RUN sed -i "s|__BUILD_SHA__|${BUILD_SHA}|g" /usr/share/nginx/html/index.html /etc/nginx/nginx.conf \
    && chown -R nginx:nginx /usr/share/nginx/html /var/cache/nginx /var/log/nginx /etc/nginx/nginx.conf \
    && chmod 755 /usr/share/nginx/html

USER nginx

EXPOSE 8080

HEALTHCHECK --interval=10s --timeout=3s --start-period=5s --retries=3 \
  CMD wget -qO- http://127.0.0.1:8080/healthz || exit 1

CMD ["nginx", "-g", "daemon off;"]
