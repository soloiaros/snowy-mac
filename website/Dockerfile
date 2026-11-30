# Production image for the Zima Board. Build with this folder as the context;
# scripts/deploy-zima.sh does that. See docs/deployment.md.
FROM node:22-alpine
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev --ignore-scripts && npm cache clean --force
COPY . .
ENV NODE_ENV=production PORT=4002
EXPOSE 4002
USER node
CMD ["node", "server.mjs"]
