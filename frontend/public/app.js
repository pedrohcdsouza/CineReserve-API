// CineReserve frontend - talks to the Django API through the Nginx reverse proxy (/api/*)
"use strict";

const API = "/api";
const state = {
  access: localStorage.getItem("access"),
  refresh: localStorage.getItem("refresh"),
  username: localStorage.getItem("username"),
  showtime: null,
  selected: new Set(),
};

const $ = (sel) => document.querySelector(sel);

function el(tag, props = {}, ...children) {
  const node = document.createElement(tag);
  Object.assign(node, props);
  for (const child of children) node.append(child);
  return node;
}

function toast(message, isError = false) {
  const box = $("#toast");
  box.textContent = message;
  box.className = "toast" + (isError ? " toast--error" : "");
  box.hidden = false;
  clearTimeout(toast.timer);
  toast.timer = setTimeout(() => (box.hidden = true), 3500);
}

// ---------- HTTP helper with JWT + refresh ----------
async function api(path, { method = "GET", body, auth = false, retry = true } = {}) {
  const headers = { Accept: "application/json" };
  if (body !== undefined) headers["Content-Type"] = "application/json";
  if (auth && state.access) headers.Authorization = `Bearer ${state.access}`;

  const res = await fetch(API + path, {
    method,
    headers,
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });

  if (res.status === 401 && auth && retry && state.refresh) {
    const ok = await refreshToken();
    if (ok) return api(path, { method, body, auth, retry: false });
    logout();
  }

  const data = res.status === 204 ? null : await res.json().catch(() => null);
  if (!res.ok) {
    const detail = data && (data.detail || JSON.stringify(data));
    throw new Error(detail || `HTTP ${res.status}`);
  }
  return data;
}

async function refreshToken() {
  try {
    const data = await api("/auth/token/refresh/", { method: "POST", body: { refresh: state.refresh }, retry: false });
    saveSession({ access: data.access, refresh: state.refresh, username: state.username });
    return true;
  } catch {
    return false;
  }
}

// ---------- Health (front -> proxy -> backend -> db/redis) ----------
async function checkHealth() {
  const badge = $("#api-status");
  try {
    const res = await fetch(`${API}/health/`, { cache: "no-store" });
    const data = await res.json();
    const ok = data.status === "ok";
    badge.className = "status " + (ok ? "status--ok" : "status--degraded");
    badge.textContent = ok ? "API online" : "API degradada";
    badge.dataset.state = ok ? "ok" : "degraded";
    badge.title = Object.entries(data.checks || {}).map(([k, v]) => `${k}: ${v}`).join("\n");
  } catch {
    badge.className = "status status--down";
    badge.textContent = "API offline";
    badge.dataset.state = "down";
  }
}

// ---------- Auth ----------
function saveSession({ access, refresh, username }) {
  Object.assign(state, { access, refresh, username });
  localStorage.setItem("access", access);
  localStorage.setItem("refresh", refresh);
  localStorage.setItem("username", username);
  renderAuth();
}

function logout() {
  state.access = state.refresh = state.username = null;
  localStorage.removeItem("access");
  localStorage.removeItem("refresh");
  localStorage.removeItem("username");
  renderAuth();
}

function renderAuth() {
  const logged = Boolean(state.access);
  $("#auth-card").hidden = logged;
  $("#tickets-card").hidden = !logged;
  $("#logout-btn").hidden = !logged;
  const label = $("#user-label");
  label.hidden = !logged;
  label.textContent = logged ? `Olá, ${state.username}` : "";
  updateBuyButton();
  if (logged) loadTickets();
}

async function login(username, password) {
  const data = await api("/auth/token/", { method: "POST", body: { username, password } });
  saveSession({ access: data.access, refresh: data.refresh, username });
  toast(`Bem-vindo, ${username}!`);
}

$("#login-form").addEventListener("submit", async (event) => {
  event.preventDefault();
  const form = new FormData(event.target);
  try {
    await login(form.get("username"), form.get("password"));
    event.target.reset();
  } catch (err) {
    toast("Login inválido: " + err.message, true);
  }
});

$("#register-form").addEventListener("submit", async (event) => {
  event.preventDefault();
  const form = new FormData(event.target);
  const body = Object.fromEntries(form.entries());
  try {
    await api("/auth/register/", { method: "POST", body });
    await login(body.username, body.password);
    event.target.reset();
  } catch (err) {
    toast("Erro no cadastro: " + err.message, true);
  }
});

$("#logout-btn").addEventListener("click", logout);

// ---------- Showtimes & seats ----------
const fmtDate = (iso) =>
  new Date(iso).toLocaleString("pt-BR", { dateStyle: "short", timeStyle: "short" });

async function loadShowtimes() {
  const list = $("#showtimes");
  try {
    const data = await api("/showtime/");
    const items = data.results || data;
    list.replaceChildren();
    if (!items.length) {
      list.append(el("li", { className: "muted", textContent: "Nenhuma sessão cadastrada." }));
      return;
    }
    for (const s of items) {
      const li = el(
        "li",
        { className: "clickable", tabIndex: 0 },
        el("strong", { textContent: s.movie.title }),
        el("span", { className: "muted", textContent: fmtDate(s.start_at) }),
      );
      li.dataset.testid = "showtime";
      li.addEventListener("click", () => selectShowtime(s, li));
      li.addEventListener("keydown", (e) => e.key === "Enter" && selectShowtime(s, li));
      list.append(li);
    }
  } catch (err) {
    list.replaceChildren(el("li", { className: "muted", textContent: "Erro ao carregar: " + err.message }));
  }
}

async function selectShowtime(showtime, li) {
  document.querySelectorAll("#showtimes li").forEach((n) => n.classList.remove("active"));
  li.classList.add("active");
  state.showtime = showtime;
  state.selected.clear();
  $("#seats-title").textContent = `Assentos – ${showtime.movie.title} (${fmtDate(showtime.start_at)})`;
  $("#seats-card").hidden = false;
  await loadSeats();
}

async function loadSeats() {
  const seats = await api(`/showtime/${state.showtime.id}/seats/`);
  const rows = {};
  for (const seat of seats) (rows[seat.row] ||= []).push(seat);

  const container = $("#seats");
  container.replaceChildren();
  for (const row of Object.keys(rows).sort()) {
    const rowEl = el("div", { className: "seat-row" }, el("span", { textContent: row }));
    for (const seat of rows[row].sort((a, b) => a.number - b.number)) {
      const status = seat.status.toLowerCase();
      const btn = el("button", {
        className: `seat seat--${status}${seat.kind === "VIP" ? " seat--vip" : ""}`,
        textContent: seat.number,
        title: `${seat.row}${seat.number} · ${seat.kind} · ${seat.status}`,
        disabled: seat.status !== "AVAILABLE",
      });
      btn.dataset.seatId = seat.id;
      btn.dataset.status = seat.status;
      btn.addEventListener("click", () => toggleSeat(seat.id, btn));
      rowEl.append(btn);
    }
    container.append(rowEl);
  }
  updateBuyButton();
}

function toggleSeat(id, btn) {
  if (state.selected.has(id)) {
    state.selected.delete(id);
    btn.classList.replace("seat--selected", "seat--available");
  } else {
    state.selected.add(id);
    btn.classList.replace("seat--available", "seat--selected");
  }
  updateBuyButton();
}

function updateBuyButton() {
  const btn = $("#buy-btn");
  const n = state.selected.size;
  btn.disabled = !state.access || n === 0;
  btn.textContent = !state.access
    ? "Entre para comprar"
    : n ? `Comprar ${n} ingresso(s)` : "Selecione assentos";
}

$("#buy-btn").addEventListener("click", async () => {
  const showtimeId = state.showtime.id;
  const seatIds = [...state.selected];
  try {
    // 1) temporary lock in Redis for each seat  2) transactional checkout
    for (const seatId of seatIds) {
      await api(`/showtime/${showtimeId}/seats/${seatId}/reserve/`, { method: "POST", auth: true });
    }
    await api("/order/checkout/", {
      method: "POST",
      auth: true,
      body: { showtime_id: showtimeId, seats: seatIds.map((seat_id) => ({ seat_id })) },
    });
    toast("Compra confirmada! 🎟️");
    state.selected.clear();
    await Promise.all([loadSeats(), loadTickets()]);
  } catch (err) {
    toast("Não foi possível comprar: " + err.message, true);
    await loadSeats();
  }
});

// ---------- My tickets ----------
async function loadTickets() {
  const list = $("#tickets");
  try {
    const data = await api("/order/my-tickets/", { auth: true });
    const orders = data.results || data;
    list.replaceChildren();
    if (!orders.length) {
      list.append(el("li", { className: "muted", textContent: "Você ainda não comprou ingressos." }));
      return;
    }
    for (const order of orders) {
      const first = order.tickers[0];
      const seats = order.tickers.map((t) => `${t.seat.row}${t.seat.number}`).join(", ");
      const cancel = el("button", { className: "btn btn--ghost btn--small", textContent: "Cancelar" });
      cancel.addEventListener("click", () => cancelOrder(order.id));
      const li = el(
        "li",
        {},
        el(
          "div",
          {},
          el("strong", { textContent: first ? first.showtime.movie.title : "Pedido" }),
          el("div", {
            className: "muted",
            textContent: `${first ? fmtDate(first.showtime.start_at) : ""} · Assentos: ${seats} · ${order.status}`,
          }),
        ),
        cancel,
      );
      li.dataset.testid = "ticket";
      li.dataset.orderId = order.id;
      list.append(li);
    }
  } catch (err) {
    list.replaceChildren(el("li", { className: "muted", textContent: "Erro: " + err.message }));
  }
}

async function cancelOrder(id) {
  try {
    await api(`/order/${id}/`, { method: "DELETE", auth: true });
    toast("Pedido cancelado.");
    await loadTickets();
    if (state.showtime) await loadSeats();
  } catch (err) {
    toast("Erro ao cancelar: " + err.message, true);
  }
}

// ---------- boot ----------
renderAuth();
checkHealth();
loadShowtimes();
setInterval(checkHealth, 30000);

// Rodapé: versões em execução (frontend = /version.txt gerado no build; backend = /api/health/)
(function showVersions() {
  fetch('/version.txt').then(r => (r.ok ? r.text() : 'dev')).catch(() => 'dev')
    .then(v => { document.getElementById('fe-version').textContent = v.trim(); });
  fetch('/api/health/').then(r => r.json()).then(h => h.version || 'dev').catch(() => '?')
    .then(v => { document.getElementById('be-version').textContent = v; });
})();
