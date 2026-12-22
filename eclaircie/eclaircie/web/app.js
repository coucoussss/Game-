"use strict";
const $ = (id) => document.getElementById(id);
const token = new URLSearchParams(location.search).get("t") ?? "";
const selected = new Set();
const rows = new Map();
let state = null;
let stopping = false;
let hovering = false;
let toastTimer = 0;

const number = (value, digits) => value.toLocaleString("fr-FR", { maximumFractionDigits: digits });
const size = (bytes) =>
  bytes >= 2 ** 30 ? `${number(bytes / 2 ** 30, 1)} Go` : `${number(Math.max(1, bytes / 2 ** 20), 0)} Mo`;
const plural = (count, word) => `${count} ${word}${count > 1 ? "s" : ""}`;
const sum = (apps) => apps.reduce((total, app) => total + app.memory, 0);
const setText = (element, text) => { if (element.textContent !== text) element.textContent = text; };

async function api(path, body) {
  const response = await fetch(`/api/${path}`, {
    method: body ? "POST" : "GET",
    headers: { "X-Token": token, ...(body && { "Content-Type": "application/json" }) },
    body: body && JSON.stringify(body),
  });
  const data = await response.json();
  if (!response.ok) throw new Error(data.error);
  return data;
}

async function refresh() {
  try {
    state = await api("state");
    render();
  } catch {
    setText($("headline"), "Éclaircie s'est arrêté. Relance-le pour continuer.");
  }
}

async function act(path, body) {
  try {
    const result = await api(path, body);
    await refresh();
    return result;
  } catch (error) {
    toast(error instanceof TypeError ? "Éclaircie ne répond plus. Relance-le." : error.message);
    return null;
  }
}

function toast(message) {
  $("toast").textContent = message;
  $("toast").hidden = false;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { $("toast").hidden = true; }, 6000);
}

/* ---- Affichage ---- */

function render() {
  const byKey = new Map(state.apps.map((app) => [app.key, app]));
  for (const key of selected) {
    if (!byKey.has(key) || byKey.get(key).source === "user") selected.delete(key);
  }
  renderHero();
  renderRows(byKey);
  renderAssistant();
  renderBar();
}

function renderHero() {
  const free = sum(state.apps.filter((app) => app.verdict === "stop"));
  setText($("headline"), free > 0
    ? `Tu peux libérer environ ${size(free)} de mémoire.`
    : "Rien d'inutile ne tourne en ce moment.");

  const { total, used } = state.memory;
  const strip = $("strip");
  // Les applis cochées se regroupent au bout de la bande, contre l'espace libre.
  const parts = state.apps.filter((app) => app.memory / total > 0.002)
    .sort((a, b) => selected.has(a.key) - selected.has(b.key) || b.memory - a.memory);
  const blocks = [{ label: "Système et reste", memory: Math.max(0, used - sum(parts)), kind: "system" },
    ...parts.map((app) => ({ ...app, kind: selected.has(app.key) ? "picked" : "" }))];
  while (strip.children.length > blocks.length) strip.lastChild.remove();
  while (strip.children.length < blocks.length) strip.append(document.createElement("i"));
  blocks.forEach((block, index) => {
    const element = strip.children[index];
    element.className = block.kind;
    element.style.width = `${(100 * block.memory) / total}%`;
    element.title = `${block.label} : ${size(block.memory)}`;
  });
  const legend = `${size(used)} utilisés sur ${size(total)}`;
  strip.setAttribute("aria-label", legend);
  const picked = sum(state.apps.filter((app) => selected.has(app.key)));
  setText($("legend"), picked ? `${legend}, dont environ ${size(picked)} cochés` : legend);
}

function createRow(key) {
  const row = $("row").content.firstElementChild.cloneNode(true);
  row.querySelector("input").addEventListener("change", (event) => {
    if (event.target.checked) selected.add(key); else selected.delete(key);
    render();
  });
  row.querySelector(".pin").addEventListener("click", () => {
    const app = state.apps.find((item) => item.key === key);
    if (app) act("keep", { key, keep: app.source !== "user" });
  });
  return row;
}

function renderRows(byKey) {
  for (const [key, row] of rows) {
    if (!byKey.has(key)) { row.remove(); rows.delete(key); }
  }
  for (const app of state.apps) {
    if (!rows.has(app.key)) rows.set(app.key, createRow(app.key));
    const row = rows.get(app.key);
    const kept = app.source === "user";
    const box = row.querySelector("input");
    box.checked = selected.has(app.key);
    box.disabled = kept;
    setText(row.querySelector(".name"), app.label);
    setText(row.querySelector(".meta"),
      [app.category, app.window && "fenêtre ouverte", app.source === "model" && "avis du modèle"].filter(Boolean).join(", "));
    setText(row.querySelector(".reason"), app.reason);
    setText(row.querySelector(".mem"), size(app.memory));
    setText(row.querySelector(".cpu"), app.cpu >= 0.5 ? `${number(app.cpu, 0)} % proc.` : "");
    const pin = row.querySelector(".pin");
    pin.setAttribute("aria-pressed", String(kept));
    pin.setAttribute("aria-label", `Toujours garder ${app.label}`);
    pin.title = kept ? "Ne plus garder d'office" : "Toujours garder";
  }
  for (const section of document.querySelectorAll(".group")) {
    const list = section.querySelector("ul");
    const wanted = state.apps.filter((app) => app.verdict === section.dataset.verdict).map((app) => rows.get(app.key));
    const sameRows = wanted.length === list.children.length && wanted.every((row) => row.parentNode === list);
    // On ne réordonne pas les lignes sous le curseur : on risquerait de cocher la mauvaise.
    if (sameRows && hovering) continue;
    if (wanted.some((row, index) => list.children[index] !== row) || !sameRows) {
      const focused = document.activeElement;
      list.replaceChildren(...wanted);
      if (list.contains(focused)) focused.focus({ preventScroll: true });
    }
  }
  const suggestions = state.apps.filter((app) => app.verdict === "stop");
  $("select-all").hidden = !suggestions.length;
  setText($("select-all"), suggestions.every((app) => selected.has(app.key)) ? "Tout décocher" : "Tout cocher");
  setText($("protected"),
    `${state.protected} processus du système ou d'autres comptes : protégés, donc absents de cette liste.`);
}

function renderBar() {
  const picked = state.apps.filter((app) => selected.has(app.key));
  $("bar").hidden = !picked.length;
  setText($("bar-text"), `${plural(picked.length, "appli")}, environ ${size(sum(picked))}`);
  $("stop").disabled = stopping;
  setText($("stop"), stopping ? "Arrêt en cours…" : "Arrêter");
}

function renderAssistant() {
  const ai = state.assistant;
  const ready = ai.online && Boolean(ai.model);
  $("ai-dot").className = ready ? "on" : "";
  setText($("ai-status"), ready ? `Assistant : ${ai.model}` : "Activer l'assistant");
  $("ask").disabled = ai.running;

  let message = "";
  if (ai.pull?.active) message = `Installation de l'assistant. ${ai.pull.step} : ${ai.pull.percent} %`;
  else if (!ready) message = "Sans assistant, les conseils viennent d'une liste d'applis connues.";
  else if (ai.running) message = "Le modèle choisit ce dont tu auras besoin…";
  else if (ai.error) message = ai.error;
  else if (ai.advised) message = `Conseils adaptés à : ${ai.goal}`;
  setText($("ai-message"), message);
  $("ai-message").className = ready && ai.error && !ai.running ? "bad" : "";

  $("ai-setup").hidden = ready;
  $("ai-ready").hidden = !ready;
  const pulling = Boolean(ai.pull?.active);
  $("pull").hidden = pulling;
  $("pull-progress").hidden = !pulling;
  $("pull-progress").value = ai.pull?.percent ?? 0;
  setText($("pull-text"), pulling ? `${ai.pull.step} : ${ai.pull.percent} %. Tu peux fermer ce message, ça continue.`
    : ai.pull?.error || "Tout s'installe en un clic, une seule fois. Compte environ 2 Go à télécharger.");

  const select = $("model");
  if ([...select.options].map((option) => option.value).join() !== ai.models.join()) {
    select.replaceChildren(...ai.models.map((name) => new Option(name, name)));
  }
  if (document.activeElement !== select) select.value = ai.model;
}

/* ---- Actions ---- */

function confirmStop(title, text, apps, action) {
  $("confirm-title").textContent = title;
  $("confirm-text").textContent = text;
  $("confirm-yes").textContent = action;
  $("confirm-list").replaceChildren(...apps.map((app) => {
    const item = document.createElement("li");
    const detail = document.createElement("small");
    detail.textContent = app.reason;
    item.append(app.label, detail);
    return item;
  }));
  $("confirm").showModal();
  return new Promise((resolve) => {
    const finish = (answer) => { $("confirm").onclose = null; $("confirm").close(); resolve(answer); };
    $("confirm-yes").onclick = () => finish(true);
    $("confirm-no").onclick = () => finish(false);
    $("confirm").onclose = () => resolve(false);
  });
}

async function stop(apps, force) {
  stopping = true;
  renderBar();
  const answer = await act("stop", { keys: apps.map((app) => app.key), force });
  stopping = false;
  renderBar();
  if (!answer) return;
  const having = (...outcomes) => apps.filter((app) => outcomes.includes(answer.results[app.key]));
  const stopped = having("stopped", "missing");
  const running = having("running");
  const denied = having("denied");
  stopped.forEach((app) => selected.delete(app.key));
  render();
  const messages = [];
  if (stopped.length) messages.push(`${plural(stopped.length, "appli")} en moins, environ ${size(sum(stopped))} libérés.`);
  if (denied.length) messages.push(`Le système refuse d'arrêter ${denied.map((app) => app.label).join(", ")}.`);
  if (force && running.length) messages.push(`${running.map((app) => app.label).join(", ")} résiste encore.`);
  if (messages.length) toast(messages.join(" "));
  if (running.length && !force) {
    const yes = await confirmStop("Forcer l'arrêt ?",
      "Ces applis sont encore ouvertes. Regarde d'abord si l'une d'elles te demande d'enregistrer : forcer ferait perdre ce travail.",
      running, "Forcer l'arrêt");
    if (yes) await stop(running, true);
  }
}

$("stop").addEventListener("click", async () => {
  const apps = state.apps.filter((app) => selected.has(app.key));
  if (!apps.length) return;
  const yes = await confirmStop(`Arrêter ${plural(apps.length, "appli")} ?`,
    "Enregistre d'abord ton travail en cours. Tu pourras rouvrir ces applis quand tu veux.", apps, "Arrêter");
  if (yes) stop(apps, false);
});
$("clear").addEventListener("click", () => { selected.clear(); render(); });
$("select-all").addEventListener("click", () => {
  const keys = state.apps.filter((app) => app.verdict === "stop").map((app) => app.key);
  const all = keys.every((key) => selected.has(key));
  keys.forEach((key) => (all ? selected.delete(key) : selected.add(key)));
  render();
});
$("goal-form").addEventListener("submit", (event) => {
  event.preventDefault();
  if (!state) return;
  if (!state.assistant.model) $("ai-dialog").showModal();
  else act("analyze", { goal: $("goal").value });
});
$("ai-button").addEventListener("click", () => $("ai-dialog").showModal());
$("ai-close").addEventListener("click", () => $("ai-dialog").close());
$("pull").addEventListener("click", () => act("setup", {}));
$("model").addEventListener("change", (event) => act("model", { name: event.target.value }));
$("groups").addEventListener("pointerenter", () => { hovering = true; });
$("groups").addEventListener("pointerleave", () => { hovering = false; });

(async function loop() {
  await refresh();
  setTimeout(loop, state?.assistant.running || state?.assistant.pull?.active ? 1200 : 3000);
})();
