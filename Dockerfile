# Stage 1: Build the SvelteKit frontend
FROM node:22-alpine AS frontend-builder
USER node
WORKDIR /home/node/app
COPY --chown=node:node frontend/package*.json ./
RUN npm ci || npm install
COPY --chown=node:node frontend/vite.config.js frontend/jsconfig.json ./
COPY --chown=node:node frontend/src ./src
COPY --chown=node:node frontend/static ./static
RUN npm run build

# Stage 2: Install production server dependencies (including native modules)
FROM node:22-alpine AS server-builder
WORKDIR /home/node/app
COPY server/package*.json ./
RUN apk add --no-cache python3 make g++ \
    && (npm ci --omit=dev || npm install --omit=dev)
# Audit production dependencies for high/critical security vulnerabilities (non-blocking)
RUN npm audit --omit=dev --audit-level=high || true

# Stage 3: Production runtime image
FROM node:22-alpine
LABEL maintainer="Emanuel Saramago" version="1.0.0" description="OMIE Energy Prices API and Dashboard"
WORKDIR /home/node/app

# Install curl for healthcheck, prepare directories, and remove package managers not needed at runtime
RUN apk add --no-cache curl \
    && mkdir -p /home/node/app /data \
    && chown -R node:node /home/node/app /data \
    && rm -rf /usr/local/lib/node_modules/npm \
              /usr/local/lib/node_modules/corepack \
              /usr/local/bin/npm \
              /usr/local/bin/npx \
              /usr/local/bin/corepack \
              /opt/yarn* \
              /usr/local/bin/yarn \
              /usr/local/bin/yarnpkg

# Copy production dependencies from Stage 2
COPY --chown=node:node --from=server-builder /home/node/app/node_modules ./node_modules

# Copy server application source code
COPY --chown=node:node server/ ./

# Copy compiled static frontend from Stage 1 to server's build folder
COPY --chown=node:node --from=frontend-builder /home/node/app/build ./build

VOLUME /data

ENV DB_PATH=/data/omie_prices.db
ENV FRONTEND_BUILD_PATH=/home/node/app/build

ARG PORT=3000
ENV PORT=${PORT}
EXPOSE ${PORT}

# Healthcheck to verify the server status using curl
HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
  CMD curl --fail http://localhost:${PORT}/api/status || exit 1

# Run the container as the non-root 'node' user
USER node

CMD ["node", "index.js"]
