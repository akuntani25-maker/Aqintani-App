# Sambungan Cloudflare Tunnel + penjaga "hanya satu server aktif".
FROM alpine:3.20
ARG TARGETARCH
RUN apk add --no-cache curl ca-certificates tzdata \
 && arch="${TARGETARCH:-amd64}" \
 && curl -fsSL -o /usr/local/bin/cloudflared \
      "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-${arch}" \
 && chmod +x /usr/local/bin/cloudflared \
 && cloudflared --version
COPY guard.sh /guard.sh
RUN chmod +x /guard.sh
ENTRYPOINT ["/guard.sh"]
