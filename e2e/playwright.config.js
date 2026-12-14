// @ts-check
const { defineConfig, devices } = require("@playwright/test");

module.exports = defineConfig({
  testDir: "./tests",
  timeout: 60_000,
  retries: process.env.CI ? 2 : 0,
  reporter: [["list"], ["html", { open: "never", outputFolder: "playwright-report" }]],
  use: {
    // local: https://localhost:8443 | docker compose: https://frontend | Azure: https://<app>.azurewebsites.net
    baseURL: process.env.BASE_URL || "https://localhost:8443",
    // HTTPS local usa certificado autoassinado (OpenSSL); no Azure o certificado é de CA
    ignoreHTTPSErrors: true,
    trace: "retain-on-failure",
    screenshot: "only-on-failure",
  },
  projects: [{ name: "chromium", use: { ...devices["Desktop Chrome"] } }],
});
