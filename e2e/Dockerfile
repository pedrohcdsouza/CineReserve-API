# Imagem oficial do Playwright (browsers já instalados). Versão = @playwright/test do package.json
FROM mcr.microsoft.com/playwright:v1.49.1-jammy

WORKDIR /e2e
COPY package.json ./
RUN npm install --no-audit --no-fund
COPY playwright.config.js ./
COPY tests ./tests

CMD ["npx", "playwright", "test"]
