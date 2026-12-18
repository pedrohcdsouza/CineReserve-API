// Teste ponta a ponta da API (não há frontend: a aplicação é só a API).
// Caminho validado: cliente HTTP -> Nginx (proxy reverso/HTTPS) -> Django/gunicorn -> PostgreSQL + Redis
const { test, expect } = require("@playwright/test");

test.describe("Healthcheck proxy <-> API", () => {
  test("proxy reverso está no ar @smoke", async ({ request }) => {
    const res = await request.get("/healthz");
    expect(res.ok()).toBeTruthy();
  });

  test("raiz abre a documentação da API (Swagger) via HTTPS @smoke", async ({ page, baseURL }) => {
    expect(baseURL).toMatch(/^https:\/\//);
    const res = await page.goto("/");
    expect(res.ok()).toBeTruthy();
    expect(new URL(page.url()).protocol).toBe("https:");
    expect(new URL(page.url()).pathname).toBe("/api/doc/");
    await expect(page.locator("#swagger-ui")).toBeAttached();
  });

  test("schema OpenAPI é publicado @smoke", async ({ request }) => {
    const res = await request.get("/api/schema/?format=json");
    expect(res.ok()).toBeTruthy();
    const schema = await res.json();
    expect(schema.openapi).toEqual(expect.any(String));
    expect(Object.keys(schema.paths)).toContain("/api/health/");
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

  test("sessões são lidas do banco @smoke", async ({ request }) => {
    const res = await request.get("/api/showtime/");
    expect(res.ok()).toBeTruthy();
    const data = await res.json();
    expect((data.results || data).length).toBeGreaterThan(0);
  });

  test("fluxo completo: cadastro, login, compra (POST) e cancelamento (DELETE)", async ({ request }) => {
    const user = `e2e_${Date.now()}`;
    const password = "SenhaForte#123";

    // cadastro + login (JWT)
    const reg = await request.post("/api/auth/register/", {
      data: { username: user, email: `${user}@example.com`, password },
    });
    expect(reg.status(), await reg.text()).toBe(201);
    const tok = await request.post("/api/auth/token/", { data: { username: user, password } });
    expect(tok.ok()).toBeTruthy();
    const { access } = await tok.json();
    const auth = { Authorization: `Bearer ${access}` };

    // escolhe a primeira sessão e um assento livre
    const showtimes = await (await request.get("/api/showtime/")).json();
    const showtimeId = (showtimes.results || showtimes)[0].id;
    const seatsUrl = `/api/showtime/${showtimeId}/seats/`;
    const seat = (await (await request.get(seatsUrl)).json()).find((s) => s.status === "AVAILABLE");
    expect(seat).toBeTruthy();
    const statusOf = async () =>
      (await (await request.get(seatsUrl)).json()).find((s) => s.id === seat.id).status;

    // reserva (lock no Redis) + checkout transacional (PostgreSQL)
    const lock = await request.post(`${seatsUrl}${seat.id}/reserve/`, { headers: auth });
    expect(lock.ok(), await lock.text()).toBeTruthy();
    const checkout = await request.post("/api/order/checkout/", {
      headers: auth,
      data: { showtime_id: showtimeId, seats: [{ seat_id: seat.id }] },
    });
    expect(checkout.ok(), await checkout.text()).toBeTruthy();
    expect(await statusOf()).toBe("PURCHASED");

    // o pedido aparece em "meus ingressos" e é cancelado; o assento volta a ficar livre
    const tickets = await (await request.get("/api/order/my-tickets/", { headers: auth })).json();
    const order = (tickets.results || tickets)[0];
    expect(order).toBeTruthy();
    const cancel = await request.delete(`/api/order/${order.id}/`, { headers: auth });
    expect(cancel.ok(), await cancel.text()).toBeTruthy();
    expect(await statusOf()).toBe("AVAILABLE");
  });
});
