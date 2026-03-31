const DATA_URL = "https://huggingface.co/datasets/birgermoell/human-preference/resolve/main/data/preferences.jsonl";

const metricCount = document.getElementById("metricCount");
const metricHealth = document.getElementById("metricHealth");
const winnerBars = document.getElementById("winnerBars");
const taskList = document.getElementById("taskList");
const qualityList = document.getElementById("qualityList");
const eventTableBody = document.getElementById("eventTableBody");
const jumpData = document.getElementById("jumpData");

if (jumpData) {
  jumpData.addEventListener("click", (e) => {
    e.preventDefault();
    document.getElementById("data")?.scrollIntoView({ behavior: "smooth", block: "start" });
  });
}

function escapeHtml(input) {
  const el = document.createElement("div");
  el.textContent = input;
  return el.innerHTML;
}

function barRow(label, count, total, colorClass = "") {
  const percent = total ? Math.round((count / total) * 100) : 0;
  return `
    <div class="bar-row">
      <div class="bar-meta">
        <span>${escapeHtml(label)}</span>
        <span>${count} (${percent}%)</span>
      </div>
      <div class="bar-shell">
        <div class="bar-fill ${colorClass}" style="width: ${percent}%;"></div>
      </div>
    </div>
  `;
}

function renderWinners(rows) {
  const winnerCounts = rows.reduce((acc, item) => {
    const key = item.winner || "UNKNOWN";
    acc[key] = (acc[key] || 0) + 1;
    return acc;
  }, {});
  const total = rows.length;

  winnerBars.innerHTML = Object.entries(winnerCounts)
    .sort((a, b) => b[1] - a[1])
    .map(([label, count]) => barRow(label, count, total))
    .join("");

  metricHealth.textContent = "OK";
}

function renderTasks(rows) {
  const counts = rows.reduce((acc, item) => {
    const task = item.task || "<missing>";
    acc[task] = (acc[task] || 0) + 1;
    return acc;
  }, {});

  taskList.innerHTML = Object.entries(counts)
    .sort((a, b) => b[1] - a[1])
    .map(([task, count]) => `<li>${escapeHtml(task)} <strong>(${count})</strong></li>`)
    .join("");
}

function renderQuality(rows) {
  const checks = [];

  const placeholderRows = rows.filter((r) => r.response_a === "Response A" || r.response_b === "Response B");
  if (placeholderRows.length) {
    checks.push(`⚠️ ${placeholderRows.length} row(s) still store placeholder fields from early logger behavior.`);
  } else {
    checks.push("✅ all rows currently include full response content.");
  }

  const badWinners = rows.filter((r) => !["A", "B", "Both are good", "Both are bad", "Need rerun"].includes(r.winner));
  checks.push(badWinners.length === 0 ? "✅ all winners match current schema." : `⚠️ ${badWinners.length} row(s) with unexpected winner values.`);

  const shortRows = rows.filter((r) => (!r.response_a || !r.response_b || String(r.response_a).length < 20 || String(r.response_b).length < 20));
  checks.push(shortRows.length > 0 ? `⚠️ ${shortRows.length} row(s) with very short responses.` : "✅ response bodies are present and non-empty.");

  qualityList.innerHTML = checks.map((x) => `<li>${escapeHtml(x)}</li>`).join("");
}

function renderTable(rows) {
  const latest = rows.slice(-12).reverse();
  eventTableBody.innerHTML = latest
    .map((row) => `
      <tr>
        <td>${escapeHtml(row.timestamp_utc || "")}</td>
        <td>${escapeHtml(row.task || "")}</td>
        <td>${escapeHtml(row.winner || "")}</td>
        <td>${escapeHtml(row.notes || "")}</td>
      </tr>
    `).join("");
}

async function load() {
  metricCount.textContent = "Loading...";

  try {
    const res = await fetch(DATA_URL);
    if (!res.ok) {
      throw new Error(`Could not fetch dataset (${res.status} ${res.statusText})`);
    }

    const text = await res.text();
    const rows = text
      .split("\n")
      .filter((line) => line.trim())
      .map((line) => JSON.parse(line));

    metricCount.textContent = rows.length.toString();

    renderWinners(rows);
    renderTasks(rows);
    renderQuality(rows);
    renderTable(rows);
  } catch (err) {
    console.error(err);
    metricCount.textContent = "Unavailable";
    metricHealth.textContent = "Error";
    winnerBars.innerHTML = `<p style="color:#fecaca">Could not load dataset.</p>`;
    taskList.innerHTML = `<li>Could not load tasks.</li>`;
    qualityList.innerHTML = `<li>Could not run validation.</li>`;
    eventTableBody.innerHTML = `<tr><td colspan="4">Could not load dataset rows.</td></tr>`;
  }
}

load();
