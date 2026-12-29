FROM 065810620308.dkr.ecr.eu-west-2.amazonaws.com/hof/hof-nodejs:24.24.0_1-alpine@sha256:56619f1d913ba238455d342ee83dedf34f6c7cc22c62240faac35b2e62ce2bab AS builder

USER root

# Base alpine image ships no runtime, so install node & yarn from the apk repos
RUN apk add --no-cache nodejs yarn

# Setup nodejs group & nodejs user
RUN addgroup --system nodejs --gid 998 && \
    adduser --system nodejs --uid 999 --home /app/ && \
    chown -R 999:998 /app/

WORKDIR /app
COPY . /app

# Copy package.json and yarn.lock for better layer caching
COPY --chown=999:998 package.json yarn.lock ./

# Set npm/yarn configurations for Alpine builds and Vite compatibility
RUN yarn config set network-timeout 300000 && \
    yarn config set cache-folder /tmp/yarn-cache && \
    yarn config set target_platform linux && \
    yarn config set target_arch x64 && \
    yarn config set target_libc musl

# Install dependencies with proper platform handling for Vite
RUN set -e && \
    echo "Starting yarn install..." && \
    yarn install --frozen-lockfile --production=false --verbose --network-timeout 300000 && \
    echo "Yarn install completed successfully"

# Copy the rest of the application files
COPY --chown=999:998 . /app

# Run postinstall if needed (only if script exists)
RUN if yarn run --silent --json 2>/dev/null | grep -q '"postinstall"'; then \
        yarn run postinstall; \
    else \
        echo "No postinstall script found, skipping..."; \
    fi

# Build app as root to avoid permission issues
USER root

RUN yarn build

# Create production image

FROM nginx:1.30.9-alpine@sha256:f4d899d80aace5e118306956588eb256be0a1bcac97058d98e4788cd1c9082d5 AS final
    
USER root

WORKDIR /app

# Require the Alpine 3.24 BusyBox security fixes and retain the zlib upgrade.
RUN apk add --no-cache --upgrade \
    'busybox>=1.37.0-r35' \
    'busybox-binsh>=1.37.0-r35' \
    'ssl_client>=1.37.0-r35' \
    zlib

# Remove default NGINX config
RUN rm /etc/nginx/conf.d/default.conf

COPY --from=builder /app/dist /usr/share/nginx/html/
COPY --from=builder /app/env.json /usr/share/nginx/html
COPY --from=builder /app/generate-env.sh .
COPY --from=builder /app/nginx/app.conf /etc/nginx/conf.d/default.conf
COPY --from=builder /app/nginx/nginx.conf /etc/nginx/nginx.conf

RUN chown -R 999:998 /app && \
    chown -R 999:998 /usr/share/nginx/html && \
    chown -R 999:998 /var/cache/nginx/ && \    
    chown -R 999:998 /run && \
    chmod -R 755 /app    

# Switch to non-root user for security
USER 999

HEALTHCHECK --interval=5m --timeout=3s \
    CMD curl --fail http://localhost:8080 || exit 1

EXPOSE 8080

# Generate the env values at runtime and start nginx
CMD ["sh", "-c", "./generate-env.sh && nginx -g 'daemon off;'"]
