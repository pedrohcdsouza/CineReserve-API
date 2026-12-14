// Teste ponta a ponta da saúde da conexão frontend <-> backend.
// Caminho validado: navegador -> Nginx (frontend + proxy reverso) -> Django/gunicorn -> PostgreSQL + Redis
const { test, expect } = require("@playwright/test");

test.describe("Healthcheck frontend <-> backend", () => {
  test("proxy reverso entrega o frontend @smoke", async ({ request }) => {
    const res = await request.get("/healthz");
    expect(res.ok()).toBeTruthy();

    const page = await request.get("/");
    expect(page.ok()).toBeTruthy();
    expect(await page.text()).toContain("CineReserve");
  });

  test("aplicação é servida via HTTPS @smoke", async ({ page, baseURL }) => {
    expect(baseURL).toMatch(/^https:\/\//);
    const res = await page.goto("/");
    expect(res.ok()).toBeTruthy();
    expect(new URL(page.url()).protocol).toBe("https:");
  });

  test("HTTP redireciona para HTTPS", async ({ request }) => {
    test.skip(!process.env.HTTP_URL, "HTTP_URL não definido (ex.: Azure, que já força HTTPS)");
    const res = await request.get(`${process.env.HTTP_URL}/api/health/`, { maxRedirects: 0 });
    expect(res.status()).toBe(301);
    expect(res.headers()["location"]).toMatch(/^https:\/\/.*\/api\/health\/$/);
  });

  test("API responde via proxy e dependências estão saudáveis @smoke", async ({ request }) => {
    const res = await request.get("/api/health/");
    expect(res.status()).toBe(200);
    const body = await res.json();
    expect(body).toMatchObject({ status: "ok", checks: { database: "ok", redis: "ok" } });
    expect(body.version).toEqual(expect.any(String));
  });

  test("frontend exibe API online e lista sessões vindas do banco @smoke", async ({ page }) => {
    await page.goto("/");
    await expect(page.getByTestId("api-status")).toHaveAttribute("data-state", "ok");
    await expect(page.getByTestId("api-status")).toHaveText("API online");
    // sessões são lidas do PostgreSQL pela API (GET /api/showtime/)
    await expect(page.getByTestId("showtime").first()).toBeVisible();
  });

  test("fluxo completo: cadastro, compra (POST) e cancelamento (DELETE)", async ({ page }) => {
    const user = `e2e_${Date.now()}`;
    await page.goto("/");

    // cadastro + login (POST /api/auth/register/ e /api/auth/token/)
    await page.getByText("Não tem conta? Cadastre-se").click();
    const register = page.getByTestId("register-form");
    await register.getByPlaceholder("Usuário").fill(user);
    await register.getByPlaceholder("E-mail").fill(`${user}@example.com`);
    await register.getByPlaceholder("Senha (mín. 8)").fill("SenhaForte#123");
    await register.getByRole("button", { name: "Cadastrar" }).click();
    await expect(page.getByText(`Olá, ${user}`)).toBeVisible();

    // escolhe a primeira sessão e um assento livre (GET /api/showtime/:id/seats/)
    await page.getByTestId("showtime").first().click();
    const seat = page.locator('[data-testid="seats"] button[data-status="AVAILABLE"]').first();
    await expect(seat).toBeVisible();
    const seatId = await seat.getAttribute("data-seat-id");
    await seat.click();

    // reserva (lock no Redis) + checkout transacional (PostgreSQL)
    await page.getByTestId("buy-btn").click();
    await expect(page.getByText("Compra confirmada!")).toBeVisible();
    await expect(page.locator(`[data-seat-id="${seatId}"]`)).toHaveAttribute("data-status", "PURCHASED");
    const ticket = page.getByTestId("ticket").first();
    await expect(ticket).toBeVisible();

    // cancela o pedido (DELETE /api/order/:id/) e o assento volta a ficar livre
    await ticket.getByRole("button", { name: "Cancelar" }).click();
    await expect(page.getByText("Pedido cancelado.")).toBeVisible();
    await expect(page.locator(`[data-seat-id="${seatId}"]`)).toHaveAttribute("data-status", "AVAILABLE");
  });
});
