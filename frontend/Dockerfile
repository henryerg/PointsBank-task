FROM node:24-slim AS base
WORKDIR /app

# Source code is bind-mounted; dependencies live in a volume.
FROM base AS dev
RUN mkdir -p node_modules && chown -R node:node /app
USER node
EXPOSE 5173
CMD ["npm", "run", "dev"]

FROM base AS build
COPY package.json package-lock.json ./
RUN npm ci --no-audit --no-fund
COPY . .
RUN npm run build

FROM nginx:1.30-alpine AS runtime
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /app/dist /usr/share/nginx/html
EXPOSE 80
