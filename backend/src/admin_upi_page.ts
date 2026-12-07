// Operator console for direct-UPI orders: /admin/upi
//
// Deliberately a plain server-rendered page with no build step and no secrets
// in the HTML. The admin key is typed by the operator, kept only in
// sessionStorage, and sent as a Bearer header to the existing admin APIs. That
// way the only way to mark an order paid is still the admin-gated endpoint.

export interface UpiAdminPageOptions {
  pricePaise: number;
  payeeVpa: string;
  payeeName: string;
  upiEnabled: boolean;
}

function escapeHtml(value: string): string {
  return value
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
}

export function renderUpiAdminPage(opts: UpiAdminPageOptions): string {
  const price = `₹${(opts.pricePaise / 100).toFixed(2)}`;
  return `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>FocusShield · UPI orders</title>
<style>
  :root { color-scheme: dark; }
  * { box-sizing: border-box; }
  body {
    margin: 0; padding: 24px; background: #0f1115; color: #e8ecf1;
    font: 14px/1.5 ui-sans-serif, system-ui, -apple-system, "Segoe UI", sans-serif;
  }
  h1 { font-size: 20px; margin: 0 0 4px; }
  .muted { color: #94a3b8; }
  .wrap { max-width: 980px; margin: 0 auto; }
  .card { background: #161a21; border: 1px solid #252b36; border-radius: 14px; padding: 18px; margin-top: 18px; }
  label { display: block; font-size: 12px; text-transform: uppercase; letter-spacing: .04em; color: #94a3b8; margin-bottom: 6px; }
  input, button { font: inherit; }
  input[type=password] {
    width: 100%; padding: 10px 12px; border-radius: 10px; border: 1px solid #333b49;
    background: #0f1319; color: #e8ecf1;
  }
  .row { display: flex; gap: 10px; flex-wrap: wrap; align-items: center; }
  button {
    padding: 9px 14px; border-radius: 10px; border: 1px solid #333b49;
    background: #1c222c; color: #e8ecf1; cursor: pointer; min-height: 40px;
  }
  button:hover { background: #242c38; }
  button.primary { background: #c6f24e; border-color: #c6f24e; color: #0b0d10; font-weight: 700; }
  button.primary:hover { background: #b6e23e; }
  button:disabled { opacity: .5; cursor: not-allowed; }
  .tabs { margin-top: 14px; }
  .tabs button.active { border-color: #c6f24e; color: #c6f24e; }
  table { width: 100%; border-collapse: collapse; margin-top: 12px; }
  th, td { text-align: left; padding: 10px 8px; border-bottom: 1px solid #232a35; vertical-align: top; }
  th { font-size: 12px; text-transform: uppercase; letter-spacing: .04em; color: #94a3b8; }
  code { font-family: ui-monospace, "JetBrains Mono", Consolas, monospace; }
  .ref { font-size: 15px; font-weight: 700; letter-spacing: .04em; }
  .pill { display: inline-block; padding: 2px 8px; border-radius: 999px; font-size: 12px; }
  .pill.pending { background: #3c2f14; color: #fbbf24; }
  .pill.paid { background: #14321f; color: #4ade80; }
  .pill.expired { background: #331820; color: #f87171; }
  .status { margin-top: 12px; min-height: 20px; }
  .status.err { color: #f87171; }
  .status.ok { color: #4ade80; }
  .empty { padding: 28px 8px; text-align: center; color: #94a3b8; }
  .hint { font-size: 12px; color: #94a3b8; }
</style>
</head>
<body>
<div class="wrap">
  <h1>UPI orders</h1>
  <p class="muted">
    Pay to <code>${escapeHtml(opts.payeeVpa || "not configured")}</code>
    (${escapeHtml(opts.payeeName)}) · ${escapeHtml(price)} one-time
    ${opts.upiEnabled ? "" : " · <strong>UPI checkout is disabled on this server</strong>"}
  </p>

  <div class="card">
    <label for="key">Admin key (ADMIN_API_KEY)</label>
    <div class="row">
      <input id="key" type="password" autocomplete="off" placeholder="Bearer key — kept in this tab only">
      <button id="save" class="primary">Unlock list</button>
      <button id="forget">Forget key</button>
    </div>
    <p class="hint">Stored in sessionStorage for this tab; never sent anywhere but this server.</p>
    <div id="status" class="status" role="status" aria-live="polite"></div>
  </div>

  <div class="card">
    <div class="row tabs" id="tabs">
      <button data-status="pending" class="active">Pending</button>
      <button data-status="paid">Paid</button>
      <button data-status="expired">Expired</button>
      <button data-status="all">All</button>
      <button id="refresh">Refresh</button>
    </div>
    <div id="list"><div class="empty">Enter the admin key to see orders.</div></div>
    <p class="hint">
      Confirm only after the money is actually in your account. The reference
      (FS-XXXXXX) is the note the buyer's UPI app sends; match it, then confirm.
      An expired order can still be confirmed if it was paid late. Buyers who
      reinstall restore with their reference + the recovery code shown at
      checkout — confirming payment is still what issues the token.
    </p>
  </div>
</div>
<script>
(function () {
  var KEY_STORE = "fs_admin_key";
  var status = "pending";
  var key = sessionStorage.getItem(KEY_STORE) || "";
  var listEl = document.getElementById("list");
  var statusEl = document.getElementById("status");
  var keyEl = document.getElementById("key");

  keyEl.value = key;

  function say(text, kind) {
    statusEl.textContent = text || "";
    statusEl.className = "status" + (kind ? " " + kind : "");
  }

  function rupee(paise) {
    return "\\u20b9" + (paise / 100).toFixed(2);
  }

  function when(ms) {
    if (!ms) return "—";
    var d = new Date(ms);
    return d.toLocaleString();
  }

  function pill(state) {
    var s = document.createElement("span");
    s.className = "pill " + state;
    s.textContent = state;
    return s;
  }

  function cell(text, code) {
    var td = document.createElement("td");
    if (code) {
      var c = document.createElement("code");
      c.textContent = text;
      td.appendChild(c);
    } else {
      td.textContent = text;
    }
    return td;
  }

  function confirmOrder(reference, allowExpired, button) {
    if (!key) { say("Enter the admin key first.", "err"); return; }
    var msg = allowExpired
      ? "Confirm " + reference + " as paid even though it expired?"
      : "Confirm that " + reference + " was paid?";
    if (!window.confirm(msg)) return;
    button.disabled = true;
    fetch("/upi/orders/" + encodeURIComponent(reference) + "/confirm" + (allowExpired ? "?allowExpired=1" : ""), {
      method: "POST",
      headers: { authorization: "Bearer " + key }
    })
      .then(function (res) {
        return res.json().then(function (body) { return { res: res, body: body }; });
      })
      .then(function (out) {
        if (out.res.ok && out.body.ok) {
          say("Confirmed " + reference + ". The buyer's app can now claim the unlock.", "ok");
          load();
        } else {
          say("Not confirmed: " + (out.body.error || out.res.status), "err");
          button.disabled = false;
        }
      })
      .catch(function () {
        say("Could not reach the server.", "err");
        button.disabled = false;
      });
  }

  function render(orders) {
    listEl.textContent = "";
    if (!orders.length) {
      var empty = document.createElement("div");
      empty.className = "empty";
      empty.textContent = "No " + (status === "all" ? "" : status + " ") + "orders.";
      listEl.appendChild(empty);
      return;
    }
    var table = document.createElement("table");
    var head = document.createElement("tr");
    ["Reference", "Amount", "Created", "Expires / paid", "Status", ""].forEach(function (name) {
      var th = document.createElement("th");
      th.textContent = name;
      head.appendChild(th);
    });
    table.appendChild(head);

    orders.forEach(function (order) {
      var tr = document.createElement("tr");

      var refTd = document.createElement("td");
      var ref = document.createElement("div");
      ref.className = "ref";
      ref.textContent = order.reference;
      refTd.appendChild(ref);
      var id = document.createElement("div");
      id.className = "hint";
      id.textContent = order.orderId.slice(0, 8);
      refTd.appendChild(id);
      tr.appendChild(refTd);

      tr.appendChild(cell(rupee(order.amountPaise)));
      tr.appendChild(cell(when(order.createdAt)));
      tr.appendChild(cell(order.paidAt ? "paid " + when(order.paidAt) : "expires " + when(order.expiresAt)));

      var st = document.createElement("td");
      st.appendChild(pill(order.status));
      tr.appendChild(st);

      var action = document.createElement("td");
      if (order.status === "pending") {
        var b = document.createElement("button");
        b.className = "primary";
        b.textContent = "Confirm paid";
        b.addEventListener("click", function () { confirmOrder(order.reference, false, b); });
        action.appendChild(b);
      } else if (order.status === "expired") {
        var late = document.createElement("button");
        late.textContent = "Confirm late";
        late.addEventListener("click", function () { confirmOrder(order.reference, true, late); });
        action.appendChild(late);
      }
      tr.appendChild(action);

      table.appendChild(tr);
    });
    listEl.appendChild(table);
  }

  function load() {
    if (!key) {
      listEl.textContent = "";
      var empty = document.createElement("div");
      empty.className = "empty";
      empty.textContent = "Enter the admin key to see orders.";
      listEl.appendChild(empty);
      return;
    }
    say("Loading…");
    fetch("/upi/orders?status=" + encodeURIComponent(status), {
      headers: { authorization: "Bearer " + key }
    })
      .then(function (res) {
        if (res.status === 401) throw new Error("Wrong admin key.");
        if (res.status === 503) throw new Error("Admin API is disabled on this server (ADMIN_API_KEY unset).");
        if (!res.ok) throw new Error("Server error " + res.status);
        return res.json();
      })
      .then(function (body) {
        say("Updated " + new Date().toLocaleTimeString() + " · " + body.orders.length + " order(s)");
        render(body.orders);
      })
      .catch(function (err) {
        say(err.message || "Request failed.", "err");
      });
  }

  document.getElementById("save").addEventListener("click", function () {
    key = keyEl.value.trim();
    sessionStorage.setItem(KEY_STORE, key);
    load();
  });
  keyEl.addEventListener("keydown", function (e) {
    if (e.key === "Enter") document.getElementById("save").click();
  });
  document.getElementById("forget").addEventListener("click", function () {
    key = "";
    keyEl.value = "";
    sessionStorage.removeItem(KEY_STORE);
    say("Key forgotten.");
    load();
  });
  document.getElementById("refresh").addEventListener("click", load);
  document.getElementById("tabs").addEventListener("click", function (e) {
    var target = e.target;
    if (!target || !target.dataset || !target.dataset.status) return;
    status = target.dataset.status;
    Array.prototype.forEach.call(
      document.querySelectorAll("#tabs button[data-status]"),
      function (b) { b.classList.toggle("active", b.dataset.status === status); }
    );
    load();
  });

  if (key) load();
})();
</script>
</body>
</html>`;
}
